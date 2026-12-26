import Foundation

/// 所有账号、课表、作业、设置仅保存在本机 UserDefaults，不上传开发者任何服务器。
enum LocalStore {
    static let defaults = UserDefaults.standard

    // MARK: 账号

    static func saveAccount(sid: String, pwd: String) {
        defaults.set(sid.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "account_sid")
        defaults.set(pwd, forKey: "account_pwd")
    }

    static var sid: String {
        get { defaults.string(forKey: "account_sid") ?? "" }
    }

    static var pwd: String {
        get { defaults.string(forKey: "account_pwd") ?? "" }
    }

    static var hasAccount: Bool {
        return !sid.isEmpty && !pwd.isEmpty
    }

    // MARK: 免责声明

    static var disclaimerAccepted: Bool {
        get { defaults.bool(forKey: "disclaimer_accepted") }
        set { defaults.set(newValue, forKey: "disclaimer_accepted") }
    }

    // MARK: 情侣模式

    static var couple: CoupleConfig {
        get {
            guard let data = defaults.data(forKey: "couple_config"),
                  let cfg = try? JSONDecoder().decode(CoupleConfig.self, from: data) else {
                return CoupleConfig()
            }
            return cfg
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                defaults.set(data, forKey: "couple_config")
            }
        }
    }

    // MARK: 课表缓存

    static var mySemester: Semester? {
        get {
            guard let s = defaults.string(forKey: "semester_json") else { return nil }
            return Semester.parse(s)
        }
        set {
            if let s = newValue?.jsonString() {
                defaults.set(s, forKey: "semester_json")
            }
        }
    }

    static var boySemester: Semester? {
        get {
            guard let s = defaults.string(forKey: "boy_json") else { return nil }
            return Semester.parse(s)
        }
        set {
            if let s = newValue?.jsonString() {
                defaults.set(s, forKey: "boy_json")
            }
        }
    }

    static var girlSemester: Semester? {
        get {
            guard let s = defaults.string(forKey: "girl_json") else { return nil }
            return Semester.parse(s)
        }
        set {
            if let s = newValue?.jsonString() {
                defaults.set(s, forKey: "girl_json")
            }
        }
    }

    // MARK: 作业缓存

    static var cachedWorks: [CourseWork] {
        get {
            guard let data = defaults.data(forKey: "homework_works"),
                  let arr = try? JSONDecoder().decode([CourseWork].self, from: data) else { return [] }
            return arr
        }
        set {
            if let data = try? JSONEncoder().encode(newValue) {
                defaults.set(data, forKey: "homework_works")
            }
        }
    }

    static var deletedWorkKeys: Set<String> {
        get {
            guard let arr = defaults.array(forKey: "homework_deleted") as? [String] else { return [] }
            return Set(arr)
        }
        set { defaults.set(Array(newValue), forKey: "homework_deleted") }
    }

    // MARK: 远程开关与公告

    static var gateEnabledCached: Bool {
        get { defaults.object(forKey: "gate_enabled") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "gate_enabled") }
    }

    static var gateHasCache: Bool {
        get { defaults.object(forKey: "gate_enabled") != nil }
    }

    static var gateNotice: String {
        get { defaults.string(forKey: "gate_notice") ?? "" }
        set { defaults.set(newValue, forKey: "gate_notice") }
    }

    static var announcementReadId: String {
        get { defaults.string(forKey: "gate_ann_read_id") ?? "" }
        set { defaults.set(newValue, forKey: "gate_ann_read_id") }
    }
}
