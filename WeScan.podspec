Pod::Spec.new do |spec|
  spec.name             = 'WeScan'
  spec.version          = '1.7.0-fnc.1'
  spec.summary          = 'Document Scanning Made Easy for iOS'
  spec.description      = 'Fork fnc-srl di WeScan 1.7.0: fix di compilazione (proprietà legacy rimosse) e overlay live reattivo. Riferimenti: fnc-srl/ForfettAppMobile#162.'

  spec.homepage         = 'https://github.com/fnc-srl/WeScan'
  spec.license          = { :type => 'MIT', :file => 'LICENSE' }
  spec.authors           = {
    'Boris Emorine' => 'boris@wetransfer.com',
    'Antoine van der Lee' => 'antoine@wetransfer.com'
  }
  spec.source           = { :git => 'https://github.com/fnc-srl/WeScan.git', :tag => "fnc-1.7.0-2" }
  spec.social_media_url = 'https://twitter.com/WeTransfer'

  spec.swift_version = '5.0'
  spec.ios.deployment_target = '10.0'
  spec.source_files = 'WeScan/**/*.{h,m,swift}'
  spec.resources = 'WeScan/**/*.{strings,png}'
end
