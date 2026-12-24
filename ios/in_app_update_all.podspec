Pod::Spec.new do |s|
  s.name             = 'in_app_update_all'
  s.version          = '1.0.0'
  s.summary          = 'In-app updates for direct APK, Google Play and the App Store.'
  s.homepage         = 'https://github.com/Solusi-Koding/flutter-in-app-update'
  s.license          = { :type => 'MIT', :file => '../LICENSE' }
  s.author           = 'Solusi Koding'
  s.source           = { :path => '.' }
  s.source_files     = 'in_app_update_all/Sources/in_app_update_all/**/*.swift'
  s.resource_bundles = { 'in_app_update_all_privacy' => ['in_app_update_all/Sources/in_app_update_all/PrivacyInfo.xcprivacy'] }
  s.dependency 'Flutter'
  s.platform         = :ios, '13.0'
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES', 'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386' }
  s.swift_version    = '5.0'
end
