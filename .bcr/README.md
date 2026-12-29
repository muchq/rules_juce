# Prepare the first rules_juce release

The version in the root `MODULE.bazel` determines the ZIP name, top-level
directory, GitHub tag, downstream dependency and registry directory.
The initial candidate is **0.1.0**. Generating it does not create a tag,
contact a signing service or publish anything.

## Verify the candidate

Start from the exact commit intended for release. Commit any changes first.
The generator reads Git's `HEAD`, including the templates in this directory.
Use a new output directory.

```sh
python3 ci/release.py dist/0.1.0
(cd dist/0.1.0 && shasum -a 256 -c SHA256SUMS)
bash ci/release.sh dist/0.1.0
```

The source ZIP contains tracked source files with sorted paths, fixed
timestamps and file modes, and no compression. The only content substitution
is the marked development pin in `examples/consumer/MODULE.bazel`. In the
ZIP it becomes a single versioned `bazel_dep` for rules_juce. JUCE and
compiled plug-ins are fetched or built separately.

The test regenerates and compares the candidate, extracts only Polarity
outside the checkout and uses a fresh Bazel output base. The candidate
registry comes first and the public BCR supplies transitive dependencies.
Bazel finds the release ZIP via `--distdir` and verifies its integrity
against `source.json`. The scratch module can update its own lockfile.
CI runs this check with the repository's native toolchains, including
pinned Xcode on macOS. Both runners compare against the same Linux
`bcr-candidate` artifact. This exercises the release before the public
download URL exists.

## Release and registry submission

1. Confirm the ZIP contains the [Apache-2.0 license](../LICENSE). Review the separate
   [JUCE terms and third-party notices](../README.md#licensing).
   Check the maintainer in `metadata.template.json`, the Bazel version in
   `presubmit.yml` and the [release checklist](https://github.com/muchq/rules_juce/issues/1).
2. Use the passing **main** run for the release commit. A PR artifact may
   describe a different tree. Tag that commit `v0.1.0`, prepare release
   notes and attach `rules_juce-0.1.0.zip` and `SHA256SUMS` to its GitHub
   release. The URL in `source.json` names this specific uploaded asset.
3. Download the published ZIP into a clean directory and check it against
   the original `SHA256SUMS`. Copy only `registry/modules/rules_juce/`
   into `modules/rules_juce/` of a current BCR checkout. Preserve the BCR's
   own `bazel_registry.json`. Run
   `bazel run -- //tools:bcr_validation --check=rules_juce@0.1.0` there.
   Open a [BCR contribution](https://github.com/bazelbuild/bazel-central-registry/blob/main/docs/README.md)
   and wait for its presubmits.
4. After acceptance, test a clean external Polarity copy with only the
   public registry. Switch the development pin and README to the published
   version, refresh the consumer lockfile and keep testing the checkout.

For later releases, bump the root version, keep the previously published
versions and yanks in the metadata template, and carry over the current BCR
maintainers. Add only the new version directory to the existing registry
entry. Never replace an already published archive.
