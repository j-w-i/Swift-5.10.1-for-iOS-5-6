//===----------------------------------------------------------------------===//
//
// Swift API for menu elements and storyboard creators that Apple's overlay gained with iOS 13. The SDK marks its
// own constructors unavailable in Swift in favour of these, so without them no menu element can be created, even
// inside `if #available(iOS 13.0, *)`.
//
//===----------------------------------------------------------------------===//

@_exported import UIKit

// The Objective-C factory methods under names that Swift can call. Naming the imported initializers instead would
// not work: being unavailable they lose overload resolution to the ones below, which would then call themselves.
@available(iOS 13.0, tvOS 14.0, *)
@objc private protocol _UIMenuElementFactories {
  @objc(menuWithTitle:image:identifier:options:children:)
  func makeMenu(title: String, image: UIImage?, identifier: UIMenu.Identifier?, options: UIMenu.Options,
                children: [UIMenuElement]) -> UIMenu
  @objc(actionWithTitle:image:identifier:handler:)
  func makeAction(title: String, image: UIImage?, identifier: UIAction.Identifier?,
                  handler: @escaping UIActionHandler) -> UIAction
  @objc(commandWithTitle:image:action:input:modifierFlags:propertyList:alternates:)
  func makeKeyCommand(title: String, image: UIImage?, action: Selector, input: String,
                      modifierFlags: UIKeyModifierFlags, propertyList: Any?,
                      alternates: [UICommandAlternate]) -> UIKeyCommand
  @objc(commandWithTitle:image:action:propertyList:alternates:)
  func makeCommand(title: String, image: UIImage?, action: Selector, propertyList: Any?,
                   alternates: [UICommandAlternate]) -> UICommand
}

/// The class object itself, as the receiver of its class methods.
@available(iOS 13.0, tvOS 14.0, *)
private func _factories(of cls: AnyClass) -> _UIMenuElementFactories {
  return unsafeBitCast(cls as AnyObject, to: _UIMenuElementFactories.self)
}

// A convenience initializer of the class cannot delegate to a factory method; an initializer in a protocol
// extension can assign its result to self.
@available(iOS 13.0, tvOS 14.0, *)
public protocol _UIMenuElementInitializers {}
@available(iOS 13.0, tvOS 14.0, *)
extension UIMenuElement : _UIMenuElementInitializers {}

@available(iOS 13.0, tvOS 14.0, *)
extension _UIMenuElementInitializers where Self : UIMenu {
  @_disfavoredOverload
  public init(title: String = "", image: UIImage? = nil, identifier: UIMenu.Identifier? = nil,
              options: UIMenu.Options = [], children: [UIMenuElement] = []) {
    self = _factories(of: UIMenu.self).makeMenu(title: title, image: image, identifier: identifier, options: options,
                                                children: children) as! Self
  }
}

@available(iOS 13.0, tvOS 14.0, *)
extension _UIMenuElementInitializers where Self : UIAction {
  @_disfavoredOverload
  public init(title: String = "", image: UIImage? = nil, identifier: UIAction.Identifier? = nil,
              discoverabilityTitle: String? = nil, attributes: UIMenuElement.Attributes = [],
              state: UIMenuElement.State = .off, handler: @escaping UIActionHandler) {
    let action = _factories(of: UIAction.self).makeAction(title: title, image: image, identifier: identifier,
                                                          handler: handler)
    action.discoverabilityTitle = discoverabilityTitle
    action.attributes = attributes
    action.state = state
    self = action as! Self
  }
}

@available(iOS 13.0, tvOS 14.0, *)
extension _UIMenuElementInitializers where Self : UIKeyCommand {
  @_disfavoredOverload
  public init(title: String = "", image: UIImage? = nil, action: Selector, input: String,
              modifierFlags: UIKeyModifierFlags = [], propertyList: Any? = nil, alternates: [UICommandAlternate] = [],
              discoverabilityTitle: String? = nil, attributes: UIMenuElement.Attributes = [],
              state: UIMenuElement.State = .off) {
    let command = _factories(of: UIKeyCommand.self).makeKeyCommand(
      title: title, image: image, action: action, input: input, modifierFlags: modifierFlags,
      propertyList: propertyList, alternates: alternates)
    command.discoverabilityTitle = discoverabilityTitle
    command.attributes = attributes
    command.state = state
    self = command as! Self
  }
}

@available(iOS 13.0, tvOS 14.0, *)
extension _UIMenuElementInitializers where Self : UICommand {
  @_disfavoredOverload
  public init(title: String = "", image: UIImage? = nil, action: Selector, propertyList: Any? = nil,
              alternates: [UICommandAlternate] = [], discoverabilityTitle: String? = nil,
              attributes: UIMenuElement.Attributes = [], state: UIMenuElement.State = .off) {
    let command = _factories(of: UICommand.self).makeCommand(
      title: title, image: image, action: action, propertyList: propertyList, alternates: alternates)
    command.discoverabilityTitle = discoverabilityTitle
    command.attributes = attributes
    command.state = state
    self = command as! Self
  }
}

@available(iOS 13.0, tvOS 13.0, *)
extension UIStoryboard {
  public func instantiateInitialViewController<ViewController : UIViewController>(
    creator: ((NSCoder) -> ViewController?)? = nil
  ) -> ViewController? {
    return __instantiateInitialViewController(creator: creator) as! ViewController?
  }

  public func instantiateViewController<ViewController : UIViewController>(
    identifier: String, creator: ((NSCoder) -> ViewController?)? = nil
  ) -> ViewController {
    return __instantiateViewController(withIdentifier: identifier, creator: creator) as! ViewController
  }
}
