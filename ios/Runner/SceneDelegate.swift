import Flutter
import UIKit

class SceneDelegate: FlutterSceneDelegate {
  private var rideau: UIView?

  // L'aperçu du sélecteur d'applications montre un écran vert, jamais un code.
  override func sceneWillResignActive(_ scene: UIScene) {
    super.sceneWillResignActive(scene)
    guard rideau == nil, let window else { return }
    let vue = UIView(frame: window.bounds)
    vue.backgroundColor = UIColor(red: 1 / 255, green: 97 / 255, blue: 70 / 255, alpha: 1)
    vue.autoresizingMask = [.flexibleWidth, .flexibleHeight]
    window.addSubview(vue)
    rideau = vue
  }

  override func sceneDidBecomeActive(_ scene: UIScene) {
    super.sceneDidBecomeActive(scene)
    rideau?.removeFromSuperview()
    rideau = nil
  }
}
