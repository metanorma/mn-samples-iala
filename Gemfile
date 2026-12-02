source "https://rubygems.org"

gem "metanorma-cli", github: "metanorma/metanorma-cli", branch: "main"
gem "metanorma-taste", "~> 1.1"
gem "metanorma-iho", "~> 1.4"
gem "uniword", "~> 1.5"
gem "debug"

# Kaleidl parity harness: label the compiled presentation models through
# the engine and diff against the baked numbering (bin/iala_parity).
# Released metanorma-document 0.5.19 and newer include the labeller seam
# and require kaleidl when labeling is configured.
# 0.5.28 requires Plurimath 0.12, which breaks IsoDoc 3.7.20 math rendering.
gem "metanorma-document", "~> 0.5.19", "< 0.5.28"
gem "kaleidl", "0.1.6"

gem "rspec", "~> 3.13", group: :development
