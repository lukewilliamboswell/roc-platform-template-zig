#!/usr/bin/env roc-stable
app [main!] {
	cli: platform "https://github.com/roc-lang/basic-cli/releases/download/0.28.1/7brgwR8YUqfeGrkdfF1V4GPPN7DnP7ftqub9KcrTEZtr.tar.zst",
	roc: "nightly-2026-11-25-d5a4f1e",
}

import cli.Cmd
import cli.Env
import cli.OsStr
import cli.Path
import cli.Stderr
import cli.Stdout
import src/Glue

## Regenerate `src/roc_platform_abi.zig` with `roc glue` and the nightly `roc`
## on PATH, and compare it with the committed file, or replace it with
## `--update`. Run from the repository root; `gh` needs a login or `GH_TOKEN`.
main! : List(OsStr) => Try({}, [Exit(I32)])
main! = |args| {
	result = match args.map(OsStr.display) {
		[] => run!(Check)
		["--update"] => run!(Update)
		_ => {
			_ = Stderr.line!("usage: scripts/check_glue.roc [--update]")
			return Err(Exit(2))
		}
	}
	match result {
		Ok({}) => Ok({})
		Err(message) => {
			_ = Stderr.line!("error: ${message}")
			Err(Exit(1))
		}
	}
}

committed = "src/roc_platform_abi.zig"

run! : [Check, Update] => Try({}, Str)
run! = |action| {
	version = capture!("roc", ["version"])?
	tag = Glue.nightly_tag(version).map_err(|_| "roc is not a published nightly: ${version.trim()}")?
	_ = Path.create_all!(Path.utf8(".zig-cache")).map_err(|_| "cannot create .zig-cache")?
	work = Path.display(Env.create_temp_dir_in!(Path.utf8(".zig-cache"), "glue-").map_err(|_| "cannot create a work directory")?)
	result = compare!(action, tag, work)
	_ = Path.delete_all!(Path.utf8(work))
	result
}

compare! : [Check, Update], Str, Str => Try({}, Str)
compare! = |action, tag, work| {
	name = Glue.source_name(tag)
	archive = "${work}/${name}.tar.gz"
	_ = capture!("gh", ["release", "download", tag, "--repo", "roc-lang/nightlies", "--pattern", "${name}.tar.gz", "--dir", work])?
	published = capture!("gh", ["api", "repos/roc-lang/nightlies/releases/tags/${tag}", "--jq", ".assets[] | select(.name == \"${name}.tar.gz\") | .digest"])?
	if !Glue.digest_matches(published, capture!("sha256sum", [archive])?) {
		return Err("${name}.tar.gz does not match the digest its release publishes")
	}
	_ = capture!("tar", ["-xzf", archive, "-C", work, "${name}/src/glue"])?
	generated = "${work}/out"
	Path.create_all!(Path.utf8(generated)).map_err(|_| "cannot create ${generated}")?
	_ = capture!("roc", ["glue", "${work}/${name}/src/glue/src/ZigGlue.roc", generated, "platform/main.roc"])?
	fresh = read!("${generated}/roc_platform_abi.zig")?
	match action {
		Update => Path.write_utf8!(Path.utf8(committed), fresh).map_err(|_| "cannot write ${committed}")
		Check =>
			if fresh == read!(committed)? {
				Stdout.line!("${committed} matches ${tag}").map_err(|_| "cannot write to stdout")
			} else {
				Err("${committed} differs from what ${tag} generates; run `blueprint run glue -- --update`, then review the host")
			}
	}
}

read! : Str => Try(Str, Str)
read! = |path| Path.read_utf8!(Path.utf8(path)).map_err(|_| "cannot read ${path}")

capture! : Str, List(Str) => Try(Str, Str)
capture! = |program, args| {
	output = Cmd.new(OsStr.from_str(program)).args(args.map(OsStr.from_str)).output_limit(MaxBytes(64 * 1024 * 1024)).run!().map_err(|_| "could not run ${program}")?
	match output.status {
		Exited(0) => Ok(Str.from_utf8_lossy(output.stdout_bytes))
		_ => Err("${program} failed\n${Str.from_utf8_lossy(output.stderr_bytes)}")
	}
}
