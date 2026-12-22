# Select the largest numeric patch, regardless of GitHub's publication order.
def latest($rule):
  [ .[]
    | select($rule.includePrereleases or (.isPrerelease | not))
    | .tagName
    | select(startswith($rule.series + ".") and test("^[0-9]+\\.[0-9]+\\.[0-9]+$"))
  ]
  | max_by(split(".") | map(tonumber))
  // error("No eligible FoundationDB release for " + $rule.series);

# Pinned patches inherit their series' platforms, even outside the fetched history.
[
  $rules[] as $rule
  | (latest($rule), $rule.pinned[]?) as $version
  | {version: $version, arches: ($rule.arches | unique)}
]
| unique_by(.version) as $versions
| [ $versions[] | {version, arch: .arches[]} ] as $builds
| "versions=\($versions | tojson)", "builds=\($builds | tojson)"
