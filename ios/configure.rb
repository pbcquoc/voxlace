# One-off project setup: bundle id, team, iPhone only, iOS 17, whisper.xcframework embedded.
require 'xcodeproj'
proj = Xcodeproj::Project.open('Runner.xcodeproj')
runner = proj.targets.find { |t| t.name == 'Runner' }
proj.build_configurations.each do |c|
  c.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = '17.0'
  c.build_settings['TARGETED_DEVICE_FAMILY'] = '1'
end
runner.build_configurations.each do |c|
  s = c.build_settings
  s['PRODUCT_BUNDLE_IDENTIFIER'] = 'com.voxlace.app'
  s['DEVELOPMENT_TEAM'] = '28UKPBX8XA'
  s['TARGETED_DEVICE_FAMILY'] = '1'
  s['IPHONEOS_DEPLOYMENT_TARGET'] = '17.0'
  s['FRAMEWORK_SEARCH_PATHS'] = ['$(inherited)']
end
proj.targets.select { |t| t.name == 'RunnerTests' }.each do |t|
  t.build_configurations.each do |c|
    c.build_settings['PRODUCT_BUNDLE_IDENTIFIER'] = 'com.voxlace.app.RunnerTests'
    c.build_settings['DEVELOPMENT_TEAM'] = '28UKPBX8XA'
  end
end
group = proj.main_group.find_subpath('Runner', false)
%w[Asr.swift TestSnapshot.swift].each do |f|
  next if group.files.any? { |x| x.path == f }
  runner.add_file_references([group.new_reference(f)])
end
fw_group = proj.main_group.find_subpath('Frameworks', true)
unless fw_group.files.any? { |x| x.path&.end_with?('whisper.xcframework') }
  ref = fw_group.new_reference('Frameworks/whisper.xcframework')
  ref.source_tree = 'SOURCE_ROOT'
  runner.frameworks_build_phase.add_file_reference(ref)
  embed = runner.copy_files_build_phases.find { |p| p.name == 'Embed Frameworks' } ||
          runner.new_copy_files_build_phase('Embed Frameworks')
  embed.dst_subfolder_spec = '10'
  bf = embed.add_file_reference(ref)
  bf.settings = { 'ATTRIBUTES' => %w[CodeSignOnCopy RemoveHeadersOnCopy] }
end
proj.save
puts 'ok'
