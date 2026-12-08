cask "mactendly" do
  version "0.8.1"
  sha256 "328de6c4a3bf0be79e340bd997c352ce659fba7b5b6edea3f484c7d83fb2e5bb"

  url "https://github.com/NeyRoxWZ/MacTendly/releases/download/v#{version}/MacTendly-#{version}.dmg"
  name "MacTendly"
  desc "Review Mac storage, duplicates, and system health"
  homepage "https://neyroxwz.github.io/MacTendly/"

  auto_updates true
  depends_on macos: ">= :sonoma"

  app "MacTendly.app"
end
