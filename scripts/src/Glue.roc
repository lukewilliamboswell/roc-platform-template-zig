## Which published source archive holds a nightly's glue specification.
Glue := [].{

	## The release tag in the output of `roc version`.
	nightly_tag : Str -> Try(Str, [NotANightly])
	nightly_tag = |version|
		match version.trim().split_on(" ").last() {
			Ok(word) if word.starts_with("nightly-") and word.split_on("-").len() == 5 => Ok(word)
			_ => Err(NotANightly)
		}

	## The archive's top-level directory; the archive adds `.tar.gz`.
	source_name : Str -> Str
	source_name = |tag| "roc_nightly-source-${tag.drop_prefix("nightly-")}"

	## Whether the first field of a `sha256sum` line is the digest GitHub
	## publishes for a release asset, `sha256:HEX`.
	digest_matches : Str, Str -> Bool
	digest_matches = |published, summed| {
		sum = summed.trim().split_on(" ").first() ?? ""
		sum.count_utf8_bytes() == 64 and published.trim() == "sha256:${sum}"
	}
}

expect Glue.nightly_tag("Roc compiler version nightly-2026-12-18-7727458\n") == Ok("nightly-2026-12-18-7727458")
expect Glue.nightly_tag("Roc compiler version debug-b759efd1") == Err(NotANightly)
expect Glue.nightly_tag("nightly-build") == Err(NotANightly)
expect Glue.nightly_tag("") == Err(NotANightly)
expect Glue.source_name("nightly-2026-12-18-7727458") == "roc_nightly-source-2026-12-18-7727458"

sum = "a3407158152293bd1bf7183655374502d8da5f06192aa930ed8d240a979d2679"

expect Glue.digest_matches("sha256:${sum}\n", "${sum}  archive.tar.gz\n")
expect !Glue.digest_matches("sha512:${sum}", "${sum}  archive.tar.gz")
expect !Glue.digest_matches("sha256:", "")
expect !Glue.digest_matches("", "")
