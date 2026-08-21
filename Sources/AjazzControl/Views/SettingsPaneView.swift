import SwiftUI
import AjazzKit

struct SettingsPaneView: View {
    @EnvironmentObject private var device: DeviceController

    @AppStorage("kb.disableWin")    private var disableWin = false
    @AppStorage("kb.disableAltF4")  private var disableAltF4 = false
    @AppStorage("kb.disableAltTab") private var disableAltTab = false
    @AppStorage("kb.fnToggle")      private var fnToggle = false
    @AppStorage("kb.sleepMinutes")  private var sleepMinutes = 5
    @AppStorage("kb.response")      private var response = 3

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Header("Settings", "Keyboard behaviour, stored on the keyboard itself.")

                GroupBox("Keys to ignore") {
                    VStack(alignment: .leading, spacing: 8) {
                        Toggle("Disable the Windows / Command key", isOn: $disableWin)
                        Toggle("Disable Alt + F4", isOn: $disableAltF4)
                        Toggle("Disable Alt + Tab", isOn: $disableAltTab)
                    }
                    .padding(6)
                }

                GroupBox("Behaviour") {
                    Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 12) {
                        GridRow {
                            Text("Fn layer").gridColumnAlignment(.trailing)
                            Picker("", selection: $fnToggle) {
                                Text("Hold").tag(false)
                                Text("Toggle").tag(true)
                            }
                            .pickerStyle(.segmented).frame(width: 190)
                        }
                        GridRow {
                            Text("Sleep after").gridColumnAlignment(.trailing)
                            Picker("", selection: $sleepMinutes) {
                                Text("Never").tag(0)
                                Text("1 minute").tag(1)
                                Text("3 minutes").tag(3)
                                Text("5 minutes").tag(5)
                                Text("10 minutes").tag(10)
                                Text("30 minutes").tag(30)
                            }
                            .frame(width: 190)
                        }
                        GridRow {
                            Text("Key response").gridColumnAlignment(.trailing)
                            HStack {
                                Slider(value: Binding(
                                    get: { Double(response) },
                                    set: { response = Int($0) }), in: 1...5, step: 1)
                                .frame(width: 220)
                                Text("\(response)").monospacedDigit()
                            }
                        }
                    }
                    .padding(6)
                }

                HStack {
                    Button("Apply to keyboard") {
                        device.applySettings(disableWin: disableWin,
                                             disableAltF4: disableAltF4,
                                             disableAltTab: disableAltTab,
                                             fnToggle: fnToggle,
                                             sleepMinutes: UInt8(sleepMinutes),
                                             response: UInt8(response))
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(device.busy)
                    Spacer()
                }

                GroupBox {
                    Label("""
                    These are written from the vendor software's own format but \
                    have not been confirmed on hardware yet. If something behaves \
                    oddly, hold Fn + Esc for a few seconds to factory reset the \
                    keyboard — nothing here touches firmware.
                    """, systemImage: "flask")
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(4)
                }

                Spacer()
            }
            .padding(24)
        }
    }
}
