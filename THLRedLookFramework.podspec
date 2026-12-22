Pod::Spec.new do |s|
  s.name             = 'THLRedLookFramework'
  s.version          = '0.0.3'
  s.summary          = 'Native Apple tvOS framework for 糖葫芦Haw drama browsing, JS source engine, and playback.'
  s.description      = 'Reusable tvOS SwiftUI/UIKit framework powering 糖葫芦HawTF and compatible host applications.'
  s.homepage         = 'https://github.com/never88gone/THLRedGuo'
  s.license          = { :type => 'MIT' }
  s.author           = { 'never88gone' => 'support@thltv.com' }
  s.source           = { :git => 'https://github.com/never88gone/THLRedGuo.git', :tag => s.version.to_s }

  s.platform         = :tvos, '17.0'
  s.swift_versions   = ['5.9']
  s.requires_arc     = true

  s.source_files     = [
    'tvos/THLRedLookFramework/Sources/THLRedLookFramework/**/*.swift',
    'shared/apple/*.swift',
    'ios/Runner/CENCStreamIndex.swift',
    'ios/Runner/EncryptedMediaStream.swift'
  ]
  s.exclude_files    = 'tvos/THLRedLookFramework/Sources/THLRedLookFramework/Shared/**/*'
  s.resource_bundles = {
    'THLRedLookFrameworkResources' => ['tvos/THLRedLookFramework/Resources/**/*']
  }
  s.preserve_paths   = 'assets/sources/hongguo.js'

  s.frameworks       = 'SwiftUI', 'UIKit', 'AVFoundation', 'AVKit', 'JavaScriptCore', 'MediaPlayer', 'Network', 'Security', 'CoreImage', 'CryptoKit'
  s.dependency       'Kingfisher'
  s.dependency       'Alamofire'
  s.dependency       'SwiftUIIntrospect'
  s.dependency       'THLTVTopShelf', '>= 2.2.0'
end
