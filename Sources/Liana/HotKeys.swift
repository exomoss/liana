import AppKit
import Carbon.HIToolbox

enum Command {
    case toggle
    case select(Int)

    static let bindings: [(command: Command, key: Int, modifiers: Int)] = [
        (.toggle, kVK_ANSI_F, controlKey | cmdKey),
    ] + [
        kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9,
    ].enumerated().map { (.select($0.offset), $0.element, optionKey | cmdKey) }
}

/// Global shortcuts that are only claimed while a tabbed window is in front.
@MainActor
final class HotKeys {
    private let perform: (Command) -> Void
    private var references: [EventHotKeyRef] = []

    init(perform: @escaping (Command) -> Void) {
        self.perform = perform
        var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetEventDispatcherTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var identifier = EventHotKeyID()
            GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                              nil, MemoryLayout<EventHotKeyID>.size, nil, &identifier)
            let index = Int(identifier.id)
            MainActor.assumeIsolated {
                Unmanaged<HotKeys>.fromOpaque(context).takeUnretainedValue()
                    .perform(Command.bindings[index].command)
            }
            return noErr
        }, 1, &event, Unmanaged.passUnretained(self).toOpaque(), nil)
    }

    var isEnabled = false {
        didSet {
            guard isEnabled != oldValue else { return }
            isEnabled ? register() : unregister()
        }
    }

    private func register() {
        for (index, binding) in Command.bindings.enumerated() {
            var reference: EventHotKeyRef?
            RegisterEventHotKey(UInt32(binding.key), UInt32(binding.modifiers),
                                EventHotKeyID(signature: 0x4C_49_41_4E, id: UInt32(index)),
                                GetEventDispatcherTarget(), 0, &reference)
            if let reference { references.append(reference) }
        }
    }

    private func unregister() {
        references.forEach { UnregisterEventHotKey($0) }
        references = []
    }
}
