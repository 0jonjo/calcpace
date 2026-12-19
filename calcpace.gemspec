# frozen_string_literal: true

require_relative 'lib/calcpace/version'

Gem::Specification.new do |spec|
  spec.name          = 'calcpace'
  spec.version       = Calcpace::VERSION
  spec.authors       = ['João Gilberto Saraiva']
  spec.email         = ['joaogilberto@tuta.io']

  spec.summary       = 'Running calculations: pace, race predictions, GPS track analysis, ' \
                       'heat and altitude adjustments, age grading, VO2max, and training zones.'
  spec.description   = 'Ruby gem for runners: pace, time, and distance calculations, ' \
                       'unit conversions (40+ conversions), race time predictions (Riegel, Cameron, ' \
                       'personal Riegel exponent, and Tanda marathon from training volume), ' \
                       'GPS track analysis (Haversine, elevation gain, per-km splits, ' \
                       'Minetti grade-adjusted pace), heat, humidity, and altitude adjustments, ' \
                       'age grading (2025 road tables), VO2max estimation (Daniels & Gilbert) ' \
                       'with FRIEND age/sex norms, current fitness from the best evidence ' \
                       '(best continuous effort inside a recording, race readiness by longest run), ' \
                       'and personalized training zones (Daniels paces & Karvonen heart-rate zones).'
  spec.homepage      = 'https://github.com/0jonjo/calcpace'
  spec.metadata['homepage_uri'] = 'https://calcpace.app'
  spec.metadata['source_code_uri'] = spec.homepage
  spec.license = 'MIT'
  spec.required_ruby_version = '>= 3.3.0'

  spec.metadata['changelog_uri'] = "#{spec.homepage}/blob/main/CHANGELOG.md"
  spec.metadata['documentation_uri'] = "#{spec.homepage}/blob/main/docs/USAGE.md"
  spec.metadata['rubygems_mfa_required'] = 'true'

  spec.files = Dir.chdir(File.expand_path(__dir__)) do
    `git ls-files -z`.split("\x0").reject { |f| f.match(%r{^(test|spec|features|docs)/}) }
  end
  spec.bindir        = 'exe'
  spec.executables   = spec.files.grep(%r{^exe/}) { |f| File.basename(f) }
  spec.require_paths = ['lib']
end
