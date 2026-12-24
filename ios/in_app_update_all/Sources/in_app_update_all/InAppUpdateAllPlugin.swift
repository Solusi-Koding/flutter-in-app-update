import Flutter
import StoreKit
import UIKit

public class InAppUpdateAllPlugin: NSObject, FlutterPlugin, SKStoreProductViewControllerDelegate {
  private static let prefix = "in_app_update_all."

  public static func register(with registrar: FlutterPluginRegistrar) {
    let channel = FlutterMethodChannel(
      name: "in_app_update_all", binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(InAppUpdateAllPlugin(), channel: channel)
  }

  public func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    switch call.method {
    case "info":
      let bundle = Bundle.main
      result([
        "packageName": bundle.bundleIdentifier ?? "",
        "version": bundle.infoDictionary?["CFBundleShortVersionString"] as? String ?? "",
        "build": bundle.infoDictionary?["CFBundleVersion"] as? String ?? "",
        "directSupported": false,
        "abis": [String](),
        "osVersion": UIDevice.current.systemVersion,
      ])
    case "getPref":
      result(UserDefaults.standard.string(forKey: Self.prefix + (args["key"] as? String ?? "")))
    case "setPref":
      UserDefaults.standard.set(
        args["value"] as? String, forKey: Self.prefix + (args["key"] as? String ?? ""))
      result(nil)
    case "openUrl":
      open(args["url"] as? String, result: result)
    case "openStoreSheet":
      openSheet(args["appId"] as? String, url: args["url"] as? String, result: result)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func open(_ url: String?, result: @escaping FlutterResult) {
    guard let url = url.flatMap(URL.init(string:)) else {
      result(false)
      return
    }
    UIApplication.shared.open(url) { result($0) }
  }

  private func openSheet(_ appId: String?, url: String?, result: @escaping FlutterResult) {
    guard let id = appId.flatMap(Int.init), let presenter = topController() else {
      open(url, result: result)
      return
    }
    let sheet = SKStoreProductViewController()
    sheet.delegate = self
    sheet.loadProduct(withParameters: [
      SKStoreProductParameterITunesItemIdentifier: NSNumber(value: id)
    ]) { loaded, _ in
      DispatchQueue.main.async {
        if loaded {
          presenter.present(sheet, animated: true) { result(true) }
        } else {
          self.open(url, result: result)
        }
      }
    }
  }

  private func topController() -> UIViewController? {
    let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
    let window = scenes.flatMap { $0.windows }.first { $0.isKeyWindow }
    var top = window?.rootViewController
    while let next = top?.presentedViewController { top = next }
    return top
  }

  public func productViewControllerDidFinish(_ controller: SKStoreProductViewController) {
    controller.dismiss(animated: true)
  }
}
