# frozen_string_literal: true

require 'digest'
require 'fileutils'
require 'open3'
require 'rbconfig'
require 'tmpdir'

# Run with `bundle exec rspec spec/iala_parity_spec.rb`. The examples run the
# harness in the repository's bundle (Gemfile: metanorma-cli and rspec; the
# repository commits no Gemfile.lock, see 8034ba0).
# By default the corpus uses the local ladl-profiles checkout, compiles
# presentation XML from a scratch copy of each source directory (so the
# checked-in relaton cache stays untouched), and reads the deposited PDFs
# from reference-docs.
# IALA_PARITY_PROFILE, IALA_PARITY_XML_DIR and IALA_PARITY_PDF_DIR override
# those inputs. Override directories use lowercase document IDs.
RSpec.describe 'IALA Kaleidl parity' do
  let(:root) { File.expand_path('..', __dir__) }

  def run_bundle(*args)
    Open3.capture3(
      { 'BUNDLE_GEMFILE' => File.join(root, 'Gemfile') },
      'bundle', *args, chdir: root
    )
  end

  # Compiles sources/<id> from a copy under output, so metanorma's relaton
  # cache writes land in the scratch directory and not in the repository.
  # It runs inside the copy because asciidoctor jails includes to the cwd.
  def compile_presentation(id, output)
    work = File.join(output, 'src')
    FileUtils.cp_r(File.join(root, 'sources', id.downcase), work)
    stdout, stderr, status = Open3.capture3(
      { 'BUNDLE_GEMFILE' => File.join(root, 'Gemfile') },
      'bundle', 'exec', 'metanorma', 'compile', '-x', 'xml,presentation',
      '-o', output, 'document.adoc', chdir: work
    )
    expect(status.success?).to eq(true), stdout + stderr
    File.join(output, 'document.presentation.xml')
  end

  def tree_digest(dir)
    Dir.glob(File.join(dir, '**', '*'), File::FNM_DOTMATCH).select { |f| File.file?(f) }.sort
       .to_h { |f| [f.delete_prefix(dir), Digest::SHA256.file(f).hexdigest] }
  end

  it 'does not track a Gemfile.lock (maintainers removed it in 8034ba0)' do
    stdout, _stderr, status = Open3.capture3('git', 'ls-files', 'Gemfile.lock', chdir: root)
    expect(status.success?).to eq(true)
    expect(stdout).to be_empty
  end

  it 'tracks no metanorma abort artifacts' do
    stdout, _stderr, status = Open3.capture3('git', 'ls-files', '*.abort', chdir: root)
    expect(status.success?).to eq(true)
    expect(stdout).to be_empty
  end

  it 'builds the G1195 presentation model from source without writing into the repository' do
    cache = File.join(root, 'sources', 'g1195', 'relaton')
    before = tree_digest(cache)
    root_entries = Dir.children(root).sort
    Dir.mktmpdir('iala-g1195') do |output|
      expect(File).to exist(compile_presentation('G1195', output))
    end
    expect(tree_digest(cache)).to eq(before)
    expect(Dir.children(root).sort - root_entries).to be_empty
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

    compile_presentation(id, output)
  end

  def parity_pdf(id)
    return File.join(ENV.fetch('IALA_PARITY_PDF_DIR'), "#{id.downcase}.pdf") if ENV.key?('IALA_PARITY_PDF_DIR')

    paths = Dir.glob(File.join(root, 'reference-docs', '**', "#{id}[ -]*.pdf"))
    expect(paths.size).to eq(1), "Expected one deposited PDF for #{id}, found #{paths.inspect}"
    paths.first
  end

  # The Gemfile names metanorma-cli alone (77e3bde), so both gems come in
  # transitively. Floors: metanorma-document 0.5.19 is the first release
  # with the labeller seam; kaleidl 0.1.12 is the floor of the
  # `kaleidl ~> 0.1.12` requirement in the metanorma-document 0.5.52 gemspec.
  it 'loads the released labeller and the kaleidl engine from the bundle' do
    stdout, stderr, status = run_bundle('exec', RbConfig.ruby, '-e', <<~RUBY)
      require "metanorma/document"
      require "metanorma/html/labeller"
      require "kaleidl"
      puts Gem.loaded_specs.fetch("kaleidl").version
      puts Gem.loaded_specs.fetch("metanorma-document").version
    RUBY
    expect(status.success?).to eq(true), stderr
    engine, document = stdout.lines.last(2).map(&:strip)
    expect(Gem::Version.new(engine)).to be >= Gem::Version.new('0.1.12')
    expect(Gem::Version.new(document)).to be >= Gem::Version.new('0.5.19')
  end

  # Gaps that also show on main with the same released gems. RSpec fails a
  # pending example as soon as it passes, so the upstream fix will show here.
  pending_gaps = {
    'G1199' => 'REFERENCES label lost on the released stack (metanorma-document 0.5.52 / ' \
               'kaleidl 0.1.23): since metanorma-document 0.5.31 the Labeller leaves a ' \
               'top-level references section without normative="true" unnumbered; ' \
               'waits for the metanorma/metanorma-document card that restores IALA numbering'
  }

  {
    'G1195' => [41, 41],
    'G1199' => [32, 32],
    # A rerun scored 26/27 with metanorma-document 0.5.52, kaleidl 0.1.23
    # (metanorma-cli 1.19.7, metanorma-iho 1.4.21) and these inputs:
    # ladl-profiles e1008d4d562acb30c8949877a37c4e2cb421e3be
    # mn-samples-iala cfecdc58f0c3162f922521ebafedf95f0cae5e97 (sources as on main)
    # The one miss is PDF 10 "REFERENCES", the same Labeller gap as G1199.
    'G1201' => [26, 27],
    'S1040' => [8, 8],
    'S1050' => [8, 8]
  }.each do |id, (matched, total)|
    it "matches #{matched} of #{total} deposited headings in #{id}" do
      pending(pending_gaps[id]) if pending_gaps.key?(id)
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
