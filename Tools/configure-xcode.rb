#!/usr/bin/env ruby
# Re-runnable addition of Miniport's host-owned WidgetKit extension and UI tests.
require 'xcodeproj'

# Xcode 16+ permits header-phase exclusions in synchronized groups too.
objects = Xcodeproj::Project::Object
objects::PBXFileSystemSynchronizedGroupBuildPhaseMembershipExceptionSet.class_eval do
  attribute :attributes_by_relative_path, Hash
  def display_name
    "Synchronized group build phase exclusions"
  end
end
objects::PBXFileSystemSynchronizedGroupBuildPhaseMembershipExceptionSet
  .attributes.find { |attribute| attribute.name == :build_phase }
  .classes << objects::PBXHeadersBuildPhase

project = Xcodeproj::Project.open('LiveContainer.xcodeproj')
# Preserve upstream's framework signing metadata on Xcodeproj versions that
# previously omitted this Xcode 16 field during serialization.
project.objects.find { |object| object.uuid == '172CA8C32D9D76AD00CF6989' }
  .attributes_by_relative_path = { 'Frameworks/CydiaSubstrate.framework' => ['CodeSignOnCopy', 'RemoveHeadersOnCopy'] }
host = project.targets.find { |target| target.name == 'LiveContainer' }
unless project.targets.any? { |target| target.name == 'MiniportWidgets' }
  widget = project.new_target(:app_extension, 'MiniportWidgets', :ios, '17.0')
  files = ['Widgets/MiniportWidgets.swift',
           'LiveContainerSwiftUI/Miniport/WidgetSupport/WidgetData.swift',
           'LiveContainerSwiftUI/Miniport/WidgetSupport/MiniportWidgetFace.swift']
  files.each { |path| widget.source_build_phase.add_file_reference(project.main_group.new_file(path)) }
  widget.build_configurations.each do |config|
    config.build_settings.merge!({
      'PRODUCT_BUNDLE_IDENTIFIER' => '$(LIVECONTAINER_BUNDLE_IDENTIFIER).widgets',
      'SWIFT_VERSION' => '5.0', 'INFOPLIST_FILE' => 'Widgets/Info.plist',
      'GENERATE_INFOPLIST_FILE' => 'YES', 'MARKETING_VERSION' => '3.8.15',
      'CURRENT_PROJECT_VERSION' => '3.8.15', 'CODE_SIGN_ENTITLEMENTS' => 'Widgets/MiniportWidgets.entitlements',
      'TARGETED_DEVICE_FAMILY' => '1', 'APPLICATION_EXTENSION_API_ONLY' => 'YES', 'SKIP_INSTALL' => 'YES'
    })
    config.base_configuration_reference = project.files.find { |file| file.path == 'xcconfigs/Global.xcconfig' } || project.main_group.new_file('xcconfigs/Global.xcconfig')
  end
  host.add_dependency(widget)
  embed = host.copy_files_build_phases.find { |phase| phase.name == 'Embed Foundation Extensions' }
  embed.add_file_reference(widget.product_reference).settings = { 'ATTRIBUTES' => ['RemoveHeadersOnCopy'] }
end

unless project.targets.any? { |target| target.name == 'MiniportUITests' }
  tests = project.new_target(:ui_test_bundle, 'MiniportUITests', :ios, '17.0')
  tests.source_build_phase.add_file_reference(project.main_group.new_file('UITests/MiniportUITests.swift'))
  tests.add_dependency(host)
  tests.build_configurations.each do |config|
    config.build_settings.merge!({
      'PRODUCT_BUNDLE_IDENTIFIER' => 'com.undivisible.miniport.uitests',
      'SWIFT_VERSION' => '5.0', 'GENERATE_INFOPLIST_FILE' => 'YES',
      'TEST_TARGET_NAME' => 'LiveContainer', 'TARGETED_DEVICE_FAMILY' => '1'
    })
  end
end
project.targets.select { |target| ['MiniportWidgets', 'MiniportUITests'].include?(target.name) }.each do |target|
  target.build_configurations.each { |config| config.build_settings['PRODUCT_NAME'] = '$(TARGET_NAME)' }
end
project.save
scheme = Xcodeproj::XCScheme.new
scheme.add_build_target(host)
scheme.set_launch_target(host)
scheme.add_test_target(project.targets.find { |target| target.name == 'MiniportUITests' })
scheme.save_as(project.path, 'Miniport', true)
puts 'Miniport scheme, WidgetKit extension, and UI test target are configured.'
