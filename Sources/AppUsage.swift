import XPC

/// What one app is using, with all its helper processes added together. Sent from the activity helper to Toggles.
struct AppUsage: Equatable, Identifiable {
    var path: String  // of the app, or of the program if it isn't part of one
    var name: String
    var cpu: Double  // percent of one core, like Activity Monitor
    var memory: UInt64  // bytes
    var isApp: Bool
    var canQuit = false

    var id: String { path }

    var message: xpc_object_t {
        let message = xpc_dictionary_create_empty()
        xpc_dictionary_set_string(message, "path", path)
        xpc_dictionary_set_string(message, "name", name)
        xpc_dictionary_set_double(message, "cpu", cpu)
        xpc_dictionary_set_uint64(message, "memory", memory)
        xpc_dictionary_set_bool(message, "isApp", isApp)
        xpc_dictionary_set_bool(message, "canQuit", canQuit)
        return message
    }

    init(path: String, name: String, cpu: Double, memory: UInt64, isApp: Bool) {
        (self.path, self.name, self.cpu, self.memory, self.isApp) = (path, name, cpu, memory, isApp)
    }

    init?(_ message: xpc_object_t) {
        guard xpc_get_type(message) == XPC_TYPE_DICTIONARY, let path = xpc_dictionary_get_string(message, "path"), let name = xpc_dictionary_get_string(message, "name") else { return nil }
        self.init(path: String(cString: path), name: String(cString: name), cpu: xpc_dictionary_get_double(message, "cpu"),
                  memory: xpc_dictionary_get_uint64(message, "memory"), isApp: xpc_dictionary_get_bool(message, "isApp"))
        canQuit = xpc_dictionary_get_bool(message, "canQuit")
    }

    var cpuText: String { cpu < 9.95 ? "\((cpu * 10).rounded() / 10)%" : "\(Int(cpu.rounded()))%" }
    var memoryText: String {
        let megabytes = Double(memory) / 1_048_576
        return megabytes < 999.5 ? "\(Int(megabytes.rounded())) MB" : "\((megabytes / 1024 * 10).rounded() / 10) GB"
    }
}
