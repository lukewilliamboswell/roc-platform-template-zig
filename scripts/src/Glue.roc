## Which published source archive holds a Roc release's glue specification.
Glue := [].{

	## The release number in the output of `roc version`.
	release : Str -> Try(Str, [NotARelease])
	release = |version| {
		word = version.trim().split_on(" ").last() ?? ""
		parts = word.split_on("-").first() ?? ""
		if (parts.split_on(".").len() == 3 and parts.split_on(".").all(is_number)) Ok(word) else Err(NotARelease)
	}

	## The archive's top-level directory; the archive adds `.tar.gz`.
	source_name : Str -> Str
	source_name = |version| "roc-source-${version}"

	## Whether the first field of a `sha256sum` line is the digest GitHub
	## publishes for a release asset, `sha256:HEX`.
	digest_matches : Str, Str -> Bool
	digest_matches = |published, summed| {
		sum = summed.trim().split_on(" ").first() ?? ""
		sum.count_utf8_bytes() == 64 and published.trim() == "sha256:${sum}"
	}
}

is_number : Str -> Bool
is_number = |text| !text.is_empty() and text.to_utf8().all(|byte| byte >= '0' and byte <= '9')

expect Glue.release("Roc compiler version 0.1.0\n") == Ok("0.1.0")
expect Glue.release("Roc compiler version 0.2.0-RC1\n") == Ok("0.2.0-RC1")
expect Glue.release("Roc compiler version nightly-2026-12-18-7727458") == Err(NotARelease)
expect Glue.release("Roc compiler version debug-b759efd1") == Err(NotARelease)
expect Glue.release("") == Err(NotARelease)
expect Glue.source_name("0.1.0") == "roc-source-0.1.0"

sum = "a3407158152293bd1bf7183655374502d8da5f06192aa930ed8d240a979d2679"

expect Glue.digest_matches("sha256:${sum}\n", "${sum}  archive.tar.gz\n")
expect !Glue.digest_matches("sha512:${sum}", "${sum}  archive.tar.gz")
expect !Glue.digest_matches("sha256:", "")
expect !Glue.digest_matches("", "")
