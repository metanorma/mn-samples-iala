# frozen_string_literal: true

require 'open3'
require 'rbconfig'
require 'tmpdir'

# Run with `rspec spec/iala_parity_spec.rb` from a Ruby environment with RSpec
# installed. The examples run the harness in the repository's frozen bundle.
# By default the corpus uses the local ladl-profiles checkout, compiles
# presentation XML, and reads the deposited PDFs from reference-docs.
# IALA_PARITY_PROFILE, IALA_PARITY_XML_DIR and IALA_PARITY_PDF_DIR override
# those inputs. Override directories use lowercase document IDs.
RSpec.describe 'IALA Kaleidl parity' do
  let(:root) { File.expand_path('..', __dir__) }

  it 'declares only the approved metanorma-document release constraint' do
    require 'bundler'
    definition = Bundler::Definition.build(File.join(root, 'Gemfile'), File.join(root, 'Gemfile.lock'), nil)
    dependency = definition.dependencies.find { |dep| dep.name == 'metanorma-document' }
    expect(dependency.requirement).to eq(Gem::Requirement.new('~> 0.5.19'))
  end

  it 'builds the G1195 presentation model from source' do
    Dir.mktmpdir('iala-g1195') do |output|
      stdout, stderr, status = Open3.capture3(
        { 'BUNDLE_GEMFILE' => File.join(root, 'Gemfile') },
        'bundle', 'exec', 'metanorma', 'compile', '-x', 'xml,presentation',
        '-o', output, 'sources/g1195/document.adoc', chdir: root
      )
      expect(status.success?).to eq(true), stdout + stderr
      expect(File).to exist(File.join(output, 'document.presentation.xml'))
    end
  end

  it 'locks a SHA-256 checksum for every RubyGems package' do
    require 'bundler'
    lock = Bundler::LockfileParser.new(File.read(File.join(root, 'Gemfile.lock')))
    checksums = File.read(File.join(root, 'Gemfile.lock')).split(/^CHECKSUMS\n/, 2).last.lines
    missing = lock.specs.select { |spec| spec.source.instance_of?(Bundler::Source::Rubygems) }.reject do |spec|
      checksums.any? { |line| line.match?(/\A  #{Regexp.escape(spec.lock_name)} sha256=[a-f0-9]{64}\b/) }
    end
    expect(missing.map(&:lock_name)).to be_empty
  end

  def run_bundle(*args)
    Open3.capture3(
      { 'BUNDLE_FROZEN' => 'true', 'BUNDLE_GEMFILE' => File.join(root, 'Gemfile') },
      'bundle', *args, chdir: root
    )
  end

  def parity_profile(id, output)
    return ENV.fetch('IALA_PARITY_PROFILE') if ENV.key?('IALA_PARITY_PROFILE')

    family = id.start_with?('G') ? 'guideline' : 'standard'
    checkout = File.expand_path('~/metanorma/ladl-profiles')
    revision = 'e1008d4d562acb30c8949877a37c4e2cb421e3be'
    file = "iala_#{family}_label_style.lml"
    contents, stderr, status = Open3.capture3('git', '-C', checkout, 'show', "#{revision}:#{file}")
    expect(status.success?).to eq(true), "Set IALA_PARITY_PROFILE or provide the pinned profile checkout. #{stderr}"
    path = File.join(output, file)
    File.write(path, contents)
    path
  end

  def parity_xml(id, output)
    if ENV.key?('IALA_PARITY_XML_DIR')
      return File.join(ENV.fetch('IALA_PARITY_XML_DIR'), "#{id.downcase}.presentation.xml")
    end

    stdout, stderr, status = run_bundle(
      'exec', 'metanorma', 'compile', '-x', 'xml,presentation',
      '-o', output, "sources/#{id.downcase}/document.adoc"
    )
    expect(status.success?).to eq(true), stdout + stderr
    File.join(output, 'document.presentation.xml')
  end

  def parity_pdf(id)
    return File.join(ENV.fetch('IALA_PARITY_PDF_DIR'), "#{id.downcase}.pdf") if ENV.key?('IALA_PARITY_PDF_DIR')

    paths = Dir.glob(File.join(root, 'reference-docs', '**', "#{id}[ -]*.pdf"))
    expect(paths.size).to eq(1), "Expected one deposited PDF for #{id}, found #{paths.inspect}"
    paths.first
  end

  it 'loads the released labeller and the pinned engine from the frozen bundle' do
    stdout, stderr, status = run_bundle('exec', RbConfig.ruby, '-e', <<~RUBY)
      require "metanorma/document"
      require "metanorma/html/labeller"
      require "kaleidl"
      puts Gem.loaded_specs.fetch("kaleidl").version
      puts Gem.loaded_specs.fetch("metanorma-document").version
    RUBY
    expect(status.success?).to eq(true), stderr
    engine, document = stdout.lines.last(2).map(&:strip)
    expect(engine).to eq('0.1.6')
    expect(Gem::Requirement.new('~> 0.5.19')).to be_satisfied_by(Gem::Version.new(document))
  end

  {
    'G1195' => [41, 41],
    'G1199' => [32, 32],
    # A rerun scored 18/27 with metanorma-document 0.5.27 and these inputs:
    # ladl-profiles e1008d4d562acb30c8949877a37c4e2cb421e3be
    # mn-samples-iala 0909f86a8c56c211c3128c648ba2829e38900697
    'G1201' => [18, 27],
    'S1040' => [8, 8],
    'S1050' => [8, 8]
  }.each do |id, (matched, total)|
    it "matches #{matched} of #{total} deposited headings in #{id}" do
      Dir.mktmpdir("iala-#{id.downcase}") do |output|
        stdout, stderr, status = run_bundle(
          'exec', RbConfig.ruby, 'bin/iala_parity',
          parity_profile(id, output), parity_xml(id, output), parity_pdf(id)
        )
        expect(status.exitstatus).to eq(matched == total ? 0 : 1), stdout + stderr
        expect(stdout).to include("PDF headings: #{total}; matched: #{matched}; mismatches: #{total - matched};")
      end
    end
  end
end
