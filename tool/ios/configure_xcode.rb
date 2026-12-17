#!/usr/bin/env ruby
require 'optparse'
require 'xcodeproj'

options = {
  embed_concord: false,
  with_packet_tunnel: false,
  no_codesign: false,
  bundle_id: 'com.follow.clash',
  app_group: nil,
  build_name: '0.0.1',
  build_number: '1',
}

OptionParser.new do |opts|
  opts.on('--embed-concord') { options[:embed_concord] = true }
  opts.on('--with-packet-tunnel') { options[:with_packet_tunnel] = true }
  opts.on('--no-codesign') { options[:no_codesign] = true }
  opts.on('--bundle-id ID') { |v| options[:bundle_id] = v }
  opts.on('--app-group GROUP') { |v| options[:app_group] = v }
  opts.on('--build-name NAME') { |v| options[:build_name] = v }
  opts.on('--build-number NUM') { |v| options[:build_number] = v }
end.parse!

app_group = options[:app_group] || "group.#{options[:bundle_id]}"
root_dir = File.expand_path('../..', __dir__)
ios_dir = File.join(root_dir, 'ios')
project_path = File.join(ios_dir, 'Runner.xcodeproj')
project = Xcodeproj::Project.open(project_path)

runner = project.targets.find { |t| t.name == 'Runner' }
raise 'Runner target not found' unless runner

runner.build_configurations.each do |config|
  config.build_settings['PRODUCT_BUNDLE_IDENTIFIER'] = options[:bundle_id]
  config.build_settings['MARKETING_VERSION'] = options[:build_name]
  config.build_settings['CURRENT_PROJECT_VERSION'] = options[:build_number]
  config.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = '15.0'
end

if options[:embed_concord]
  frameworks_group = project.frameworks_group
  concord_ref = frameworks_group.files.find { |f| f.path == 'Frameworks/Concord.framework' } ||
                frameworks_group.new_file('Frameworks/Concord.framework')

  embed_phase = runner.copy_files_build_phases.find { |p| p.name == 'Embed Frameworks' } ||
                runner.new_copy_files_build_phase('Embed Frameworks')
  embed_phase.dst_subfolder_spec = '10'
  unless embed_phase.files_references.include?(concord_ref)
    build_file = embed_phase.add_file_reference(concord_ref, true)
    attrs = options[:no_codesign] ? %w[RemoveHeadersOnCopy] : %w[CodeSignOnCopy RemoveHeadersOnCopy]
    build_file.settings = { 'ATTRIBUTES' => attrs }
  end

  runner.build_configurations.each do |config|
    search_paths = Array(config.build_settings['FRAMEWORK_SEARCH_PATHS'] || ['$(inherited)'])
    unless search_paths.include?('$(PROJECT_DIR)/Frameworks')
      search_paths << '$(PROJECT_DIR)/Frameworks'
    end
    config.build_settings['FRAMEWORK_SEARCH_PATHS'] = search_paths
  end
end

if options[:no_codesign]
  (project.build_configurations + runner.build_configurations).each do |config|
    config.build_settings['CODE_SIGNING_ALLOWED'] = 'NO'
    config.build_settings['CODE_SIGNING_REQUIRED'] = 'NO'
    config.build_settings['CODE_SIGN_IDENTITY'] = ''
    config.build_settings['CODE_SIGN_IDENTITY[sdk=iphoneos*]'] = ''
    config.build_settings['EXPANDED_CODE_SIGN_IDENTITY'] = ''
  end
end

if options[:with_packet_tunnel]
  [
    File.join(ios_dir, 'Runner', 'Runner.entitlements'),
    File.join(ios_dir, 'PacketTunnel', 'PacketTunnel.entitlements'),
  ].each do |ent_path|
    next unless File.exist?(ent_path)
    content = File.read(ent_path).gsub('group.com.follow.clash', app_group)
    File.write(ent_path, content)
  end

  [
    File.join(ios_dir, 'Runner', 'Info.plist'),
    File.join(ios_dir, 'PacketTunnel', 'Info.plist'),
  ].each do |plist_path|
    next unless File.exist?(plist_path)
    system('/usr/libexec/PlistBuddy', '-c', "Delete :FlClashAppGroup", plist_path, out: File::NULL, err: File::NULL)
    system('/usr/libexec/PlistBuddy', '-c', "Add :FlClashAppGroup string #{app_group}", plist_path)
  end

  runner.build_configurations.each do |config|
    config.build_settings['CODE_SIGN_ENTITLEMENTS'] = 'Runner/Runner.entitlements'
  end

  tunnel = project.targets.find { |t| t.name == 'PacketTunnel' }
  unless tunnel
    tunnel = project.new_target(:app_extension, 'PacketTunnel', :ios, '15.0', nil, :swift)
    tunnel_group = project.main_group.find_subpath('PacketTunnel', true)
    tunnel_group.set_path('PacketTunnel')
    tunnel_group.set_source_tree('<group>')

    provider_ref = tunnel_group.files.find { |f| f.path == 'PacketTunnelProvider.swift' } ||
                   tunnel_group.new_file('PacketTunnelProvider.swift')
    tunnel_group.files.find { |f| f.path == 'Info.plist' } || tunnel_group.new_file('Info.plist')
    tunnel_group.files.find { |f| f.path == 'PacketTunnel.entitlements' } ||
      tunnel_group.new_file('PacketTunnel.entitlements')

    shared_group = project.main_group.find_subpath('Shared', false)
    bridge_ref = shared_group&.files&.find { |f| f.path == 'ConcordBridge.swift' }
    tunnel.source_build_phase.add_file_reference(provider_ref, true)
    tunnel.source_build_phase.add_file_reference(bridge_ref, true) if bridge_ref

    ne_ref = project.frameworks_group.new_file(
      'System/Library/Frameworks/NetworkExtension.framework',
      :sdk_root
    )
    tunnel.frameworks_build_phase.add_file_reference(ne_ref, true)
  end

  tunnel.build_configurations.each do |config|
    config.build_settings['PRODUCT_BUNDLE_IDENTIFIER'] = "#{options[:bundle_id]}.PacketTunnel"
    config.build_settings['INFOPLIST_FILE'] = 'PacketTunnel/Info.plist'
    config.build_settings['CODE_SIGN_ENTITLEMENTS'] = 'PacketTunnel/PacketTunnel.entitlements'
    config.build_settings['SWIFT_VERSION'] = '5.0'
    config.build_settings['IPHONEOS_DEPLOYMENT_TARGET'] = '15.0'
    config.build_settings['MARKETING_VERSION'] = options[:build_name]
    config.build_settings['CURRENT_PROJECT_VERSION'] = options[:build_number]
    config.build_settings['TARGETED_DEVICE_FAMILY'] = '1,2'
    config.build_settings['APPLICATION_EXTENSION_API_ONLY'] = 'YES'
    config.build_settings['ENABLE_BITCODE'] = 'NO'
    config.build_settings['LD_RUNPATH_SEARCH_PATHS'] = [
      '$(inherited)',
      '@executable_path/Frameworks',
      '@executable_path/../../Frameworks',
    ]
  end

  unless runner.dependencies.any? { |d| d.target == tunnel }
    runner.add_dependency(tunnel)
  end

  embed_ext = runner.copy_files_build_phases.find { |p| p.name == 'Embed App Extensions' } ||
              runner.new_copy_files_build_phase('Embed App Extensions')
  embed_ext.dst_subfolder_spec = '13'
  unless embed_ext.files_references.include?(tunnel.product_reference)
    ext_file = embed_ext.add_file_reference(tunnel.product_reference, true)
    ext_file.settings = { 'ATTRIBUTES' => ['RemoveHeadersOnCopy'] }
  end
end

project.save
puts "Configured Runner.xcodeproj (bundle_id=#{options[:bundle_id]}, concord=#{options[:embed_concord]}, packet_tunnel=#{options[:with_packet_tunnel]})"
