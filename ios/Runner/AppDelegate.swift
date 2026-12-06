import CoreMotion
import Flutter
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private let pedometer = CMPedometer()

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    registerTodayStepsChannel(engineBridge.pluginRegistry)
  }

  /// "todaySteps": steps the iPhone recorded since local midnight (same source as the
  /// Health app). Returns nil when step counting is unavailable or not allowed.
  private func registerTodayStepsChannel(_ registry: FlutterPluginRegistry) {
    guard let registrar = registry.registrar(forPlugin: "TodaySteps") else { return }
    let channel = FlutterMethodChannel(name: "crossfit1000hills/steps", binaryMessenger: registrar.messenger())
    channel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "todaySteps" else {
        result(FlutterMethodNotImplemented)
        return
      }
      guard let pedometer = self?.pedometer, CMPedometer.isStepCountingAvailable() else {
        result(nil)
        return
      }
      let now = Date()
      pedometer.queryPedometerData(from: Calendar.current.startOfDay(for: now), to: now) { data, _ in
        DispatchQueue.main.async { result(data?.numberOfSteps.intValue) }
      }
    }
  }
}
