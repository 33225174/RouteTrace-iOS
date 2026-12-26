import Foundation

/// Hybrid IP metadata resolver combining:
/// 1. Persistent local JSON cache (7-day TTL, instant lookup)
/// 2. Concurrent Reverse DNS (PTR) lookup
/// 3. Multi-provider HTTPS Geo/ASN API fallback (ipwho.is -> api.ip.sb -> ipinfo.io)
/// 4. Automatic offline degradation to built-in local CIDR/ASN rules
actor IPMetadataService {

    static let shared = IPMetadataService()

    private struct CacheContainer: Codable {
        var entries: [String: IPMetadata]
    }

    private let session: URLSession
    private let cacheFileURL: URL
    private let cacheTTLSeconds: TimeInterval = 7 * 24 * 3600
    private let maxCacheEntries = 2000

    private var memoryCache: [String: IPMetadata] = [:]
    private var inFlightTasks: [String: Task<IPMetadata?, Never>] = [:]
    private var isCacheLoaded = false

    init() {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 4.0
        config.timeoutIntervalForResource = 6.0
        config.waitsForConnectivity = false
        self.session = URLSession(configuration: config)

        let cachesDir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        self.cacheFileURL = cachesDir.appendingPathComponent("routetrace_ip_metadata_cache.json")
    }

    // MARK: - Public API

    func lookup(ip: String, enableOnline: Bool, enableRDNS: Bool) async -> IPMetadata? {
        loadCacheIfNeeded()

        // Private / Special ranges never need external GeoIP API requests
        if !CIDRMatcher.isPublicRoutable(ip) {
            let rdns = enableRDNS ? await DNSResolver.reverseLookup(ip: ip) : nil
            return IPMetadata(
                ip: ip,
                asn: nil,
                asOrg: nil,
                isp: CIDRMatcher.isCarrierGradeNAT(ip) ? "运营商 CGNAT" : "本地局域网",
                country: "本地网络",
                countryCode: nil,
                region: nil,
                city: nil,
                rdns: rdns,
                source: .localRule,
                fetchedAt: Date()
            )
        }

        // 1. Check fresh local cache
        if var cached = memoryCache[ip], Date().timeIntervalSince(cached.fetchedAt) < cacheTTLSeconds {
            cached.source = .cache
            if enableRDNS && cached.rdns == nil {
                if let rdns = await DNSResolver.reverseLookup(ip: ip) {
                    cached.rdns = rdns
                    memoryCache[ip] = cached
                    persistCache()
                }
            }
            return cached
        }

        // 2. If online lookup is disabled, return local CIDR hint + optional rDNS
        if !enableOnline {
            let rdns = enableRDNS ? await DNSResolver.reverseLookup(ip: ip) : nil
            return RouteLineAnnotator.localHintMetadata(for: ip, rdns: rdns)
        }

        // 3. Deduplicate concurrent requests for the same IP
        if let existingTask = inFlightTasks[ip] {
            return await existingTask.value
        }

        let task = Task<IPMetadata?, Never> {
            async let rdnsTask: String? = enableRDNS ? DNSResolver.reverseLookup(ip: ip) : nil
            async let remoteTask: IPMetadata? = self.fetchFromRemoteProviders(ip: ip)

            let (rdns, remote) = await (rdnsTask, remoteTask)
            if var resolved = remote {
                if let rdns, !rdns.isEmpty {
                    resolved.rdns = rdns
                }
                return resolved
            }
            return RouteLineAnnotator.localHintMetadata(for: ip, rdns: rdns)
        }

        inFlightTasks[ip] = task
        let result = await task.value
        inFlightTasks[ip] = nil

        if let result, result.source != .localRule {
            storeInCache(result)
        }

        return result
    }

    func cachedCount() -> Int {
        loadCacheIfNeeded()
        return memoryCache.count
    }

    func clearCache() {
        memoryCache.removeAll()
        try? FileManager.default.removeItem(at: cacheFileURL)
    }

    // MARK: - Multi-Provider HTTPS Fetchers

    private func fetchFromRemoteProviders(ip: String) async -> IPMetadata? {
        if let meta = await fetchFromIPWhoIs(ip: ip) {
            return meta
        }
        if let meta = await fetchFromIPSB(ip: ip) {
            return meta
        }
        if let meta = await fetchFromIPInfo(ip: ip) {
            return meta
        }
        return nil
    }

    /// Provider 1: https://ipwho.is/{ip} (Free HTTPS, rich ASN + ISP + Geo, no key required)
    private func fetchFromIPWhoIs(ip: String) async -> IPMetadata? {
        guard let encodedIP = ip.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "https://ipwho.is/\(encodedIP)") else { return nil }

        struct ConnectionInfo: Decodable {
            let asn: Int?
            let org: String?
            let isp: String?
        }
        struct Response: Decodable {
            let success: Bool?
            let country: String?
            let country_code: String?
            let region: String?
            let city: String?
            let connection: ConnectionInfo?
        }

        do {
            let (data, response) = try await session.data(from: url)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { return nil }
            let decoded = try JSONDecoder().decode(Response.self, from: data)
            guard decoded.success != false else { return nil }

            return IPMetadata(
                ip: ip,
                asn: decoded.connection?.asn,
                asOrg: decoded.connection?.org,
                isp: decoded.connection?.isp,
                country: decoded.country,
                countryCode: decoded.country_code,
                region: decoded.region,
                city: decoded.city,
                rdns: nil,
                source: .ipWhoIs,
                fetchedAt: Date()
            )
        } catch {
            return nil
        }
    }

    /// Provider 2: https://api.ip.sb/geoip/{ip} (Fast HTTPS fallback)
    private func fetchFromIPSB(ip: String) async -> IPMetadata? {
        guard let encodedIP = ip.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "https://api.ip.sb/geoip/\(encodedIP)") else { return nil }

        struct Response: Decodable {
            let asn: Int?
            let asn_organization: String?
            let isp: String?
            let country: String?
            let country_code: String?
            let region: String?
            let city: String?
        }

        do {
            var request = URLRequest(url: url)
            request.setValue("RouteTrace-iOS/1.0", forHTTPHeaderField: "User-Agent")
            let (data, response) = try await session.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { return nil }
            let decoded = try JSONDecoder().decode(Response.self, from: data)

            return IPMetadata(
                ip: ip,
                asn: decoded.asn,
                asOrg: decoded.asn_organization,
                isp: decoded.isp,
                country: decoded.country,
                countryCode: decoded.country_code,
                region: decoded.region,
                city: decoded.city,
                rdns: nil,
                source: .ipSB,
                fetchedAt: Date()
            )
        } catch {
            return nil
        }
    }

    /// Provider 3: https://ipinfo.io/{ip}/json (Tertiary HTTPS fallback)
    private func fetchFromIPInfo(ip: String) async -> IPMetadata? {
        guard let encodedIP = ip.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "https://ipinfo.io/\(encodedIP)/json") else { return nil }

        struct Response: Decodable {
            let hostname: String?
            let city: String?
            let region: String?
            let country: String?
            let org: String?
        }

        do {
            let (data, response) = try await session.data(from: url)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { return nil }
            let decoded = try JSONDecoder().decode(Response.self, from: data)

            var parsedASN: Int?
            var parsedOrg: String?
            if let orgStr = decoded.org, !orgStr.isEmpty {
                let parts = orgStr.split(separator: " ", maxSplits: 1)
                if let first = parts.first, first.uppercased().hasPrefix("AS"),
                   let num = Int(first.dropFirst(2)) {
                    parsedASN = num
                    parsedOrg = parts.count > 1 ? String(parts[1]) : nil
                } else {
                    parsedOrg = orgStr
                }
            }

            return IPMetadata(
                ip: ip,
                asn: parsedASN,
                asOrg: parsedOrg,
                isp: parsedOrg,
                country: decoded.country,
                countryCode: decoded.country,
                region: decoded.region,
                city: decoded.city,
                rdns: decoded.hostname,
                source: .ipInfo,
                fetchedAt: Date()
            )
        } catch {
            return nil
        }
    }

    // MARK: - Persistent Disk Cache

    private func loadCacheIfNeeded() {
        guard !isCacheLoaded else { return }
        isCacheLoaded = true
        guard let data = try? Data(contentsOf: cacheFileURL),
              let container = try? JSONDecoder().decode(CacheContainer.self, from: data) else {
            return
        }
        let now = Date()
        memoryCache = container.entries.filter { now.timeIntervalSince($0.value.fetchedAt) < cacheTTLSeconds }
    }

    private func storeInCache(_ metadata: IPMetadata) {
        memoryCache[metadata.ip] = metadata
        if memoryCache.count > maxCacheEntries {
            let sorted = memoryCache.sorted { $0.value.fetchedAt < $1.value.fetchedAt }
            let overflow = memoryCache.count - maxCacheEntries
            for item in sorted.prefix(overflow) {
                memoryCache.removeValue(forKey: item.key)
            }
        }
        persistCache()
    }

    private func persistCache() {
        let container = CacheContainer(entries: memoryCache)
        guard let data = try? JSONEncoder().encode(container) else { return }
        try? data.write(to: cacheFileURL, options: [.atomic])
    }
}
