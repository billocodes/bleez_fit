# Lets CocoaPods (iOS) build our C++ engine as a framework called "bleez_native".
Pod::Spec.new do |s|
  s.name             = 'bleez_native'
  s.version          = '1.0.0'
  s.summary          = 'Bleez Fit C++ food suggestion engine'
  s.homepage         = 'https://example.com'
  s.license          = { :type => 'MIT' }
  s.author           = { 'Bleez Fit' => 'team@example.com' }
  s.source           = { :path => '.' }

  s.source_files        = '*.{h,cpp}'
  s.exclude_files       = 'main.cpp'          # the console demo has its own main(), so it is left out
  s.public_header_files = 'bleez_ffi.h'       # the only C-style header
  s.libraries           = 'c++'
  s.platform            = :ios, '16.0'

  s.pod_target_xcconfig = {
    'DEFINES_MODULE'            => 'YES',
    'CLANG_CXX_LANGUAGE_STANDARD' => 'c++17',
    'CLANG_CXX_LIBRARY'         => 'libc++'
  }
end
