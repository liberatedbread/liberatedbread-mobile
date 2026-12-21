import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)
    // A phone-shaped window rather than MainMenu.xib's 800x600, for the reason
    // linux/my_application.cc gives at length: every screen is laid out for a
    // phone, and the Mac build exists to run the app beside something else.
    // Content size in points; the window stays freely resizable.
    self.setContentSize(NSSize(width: 430, height: 900))

    RegisterGeneratedPlugins(registry: flutterViewController)

    super.awakeFromNib()
  }
}
