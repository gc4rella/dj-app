require 'xcodeproj'
p = Xcodeproj::Project.new('.tmpui/Live.xcodeproj')
t = p.new_target(:ui_test_bundle, 'Live', :ios, '18.0', nil, :swift)
t.add_file_references([p.main_group.new_file(File.expand_path('.tmpui/Live.swift'))])
t.build_configurations.each { |c| c.build_settings.merge!('GENERATE_INFOPLIST_FILE'=>'YES','PRODUCT_BUNDLE_IDENTIFIER'=>'com.dj-app.live','SWIFT_VERSION'=>'5.0','CODE_SIGNING_ALLOWED'=>'NO','PRODUCT_NAME'=>'Live') }
p.save
s = Xcodeproj::XCScheme.new
s.add_test_target(t); s.add_build_target(t)
s.save_as(p.path, 'Live', true)
