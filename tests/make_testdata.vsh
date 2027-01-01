#!/usr/bin/env -S v run

// Prepares tests/testdata from the test data of a pinned Minijinja revision.
//
// To update the data, change `minijinja_commit` and run this script.
// With `--check` it only compares the data and exits with code 1 if it differs.
//
// Temporary dir for `git clone` can be overwritten by TMPDIR env variable.
import os

const minijinja_repo = 'https://github.com/mitsuhiko/minijinja.git'
const minijinja_commit = '2626ca440512e82df8845836050e0b17ee41d62f'

const testdata_dir = os.join_path(os.dir(os.real_path(@FILE)), 'testdata')

// DataSource describes a directory to copy; only files whose names start with
// one of the prefixes are taken, or all of them when there are no prefixes.
struct DataSource {
	from     string
	to       string
	prefixes []string
}

const data_sources = [
	DataSource{
		from: 'minijinja/tests/lexer-inputs'
		to:   'lexer-inputs'
	},
	DataSource{
		from: 'minijinja/tests/parser-inputs'
		to:   'parser-inputs'
	},
	DataSource{
		from: 'minijinja/tests/inputs'
		to:   'inputs'
	},
	DataSource{
		from:     'minijinja/tests/snapshots'
		to:       'snapshots'
		prefixes: ['test_lexer__lexer@', 'test_parser__parser@', 'test_templates__vm@']
	},
	DataSource{
		from: 'minijinja-go/testdata/snapshots'
		to:   'go-snapshots'
	},
]

fn main() {
	args := os.args[1..]
	for arg in args {
		if arg != '--check' {
			eprintln('unknown argument: ${arg}\nusage: v run tests/make_testdata.vsh [--check]')
			exit(2)
		}
	}
	up_to_date := sync_testdata('--check' in args) or {
		eprintln('error: ${err.msg()}')
		exit(1)
	}
	if !up_to_date {
		exit(1)
	}
}

// sync_testdata returns false only when check_only is set and the data differs.
fn sync_testdata(check_only bool) !bool {
	tmp := os.join_path(os.temp_dir(), 'j2_make_testdata_${os.getpid()}')
	os.mkdir_all(tmp)!
	defer {
		os.rmdir_all(tmp) or { eprintln('cannot remove ${tmp}: ${err.msg()}') }
	}
	source := os.join_path(tmp, 'minijinja')
	expected := os.join_path(tmp, 'testdata')
	println('fetching minijinja ${minijinja_commit}...')
	fetch_minijinja(source)!
	build_testdata(source, expected)!

	changes := compare_dirs(expected, testdata_dir)!
	if changes.len == 0 {
		println('testdata is up to date')
		return true
	}
	for change in changes {
		println(change)
	}
	if check_only {
		println('testdata differs from minijinja: ${changes.len} file(s)')
		return false
	}
	replace_testdata(expected)!
	println('testdata updated: ${changes.len} file(s)')
	return true
}

fn fetch_minijinja(dir string) ! {
	os.mkdir_all(dir)!
	git(dir, ['init', '--quiet'])!
	git(dir, ['fetch', '--quiet', '--depth=1', minijinja_repo, minijinja_commit])!
	git(dir, ['-c', 'core.autocrlf=false', 'checkout', '--quiet', '--detach', 'FETCH_HEAD'])!
}

fn git(dir string, args []string) ! {
	mut command := ['git', '-C', dir]
	command << args
	result := os.exec(command)
	if result.exit_code != 0 {
		return error('git ${args.join(' ')} failed: ${result.output.trim_space()}')
	}
}

fn build_testdata(source string, target string) ! {
	for data in data_sources {
		from := os.join_path(source, data.from)
		if !os.is_dir(from) {
			return error('${data.from} does not exist in minijinja')
		}
		files := list_files(from)!.filter(has_prefix(it, data.prefixes))
		for prefix in data.prefixes {
			if !files.any(it.starts_with(prefix)) {
				return error('${data.from} has no ${prefix}* files')
			}
		}
		if files.len == 0 {
			return error('${data.from} is empty')
		}
		for file in files {
			copy_file(os.join_path(from, file), os.join_path(target, data.to, file))!
		}
	}
	go_tests := list_go_tests(os.join_path(source, 'minijinja-go'))!
	if go_tests.len == 0 {
		return error('no Go tests found in minijinja-go')
	}
	os.write_file(os.join_path(target, 'go_tests.txt'), go_tests.join('\n') + '\n')!
}

fn has_prefix(name string, prefixes []string) bool {
	return prefixes.len == 0 || prefixes.any(name.starts_with(it))
}

// list_go_tests returns sorted `path:TestName` entries.
fn list_go_tests(dir string) ![]string {
	mut tests := []string{}
	for file in list_files(dir)! {
		if !file.ends_with('_test.go') {
			continue
		}
		for line in os.read_lines(os.join_path(dir, file))! {
			if line.starts_with('func Test') {
				tests << '${file}:${line.all_after('func ').all_before('(')}'
			}
		}
	}
	tests.sort()
	return tests
}

// list_files returns sorted slash-separated paths relative to dir.
fn list_files(dir string) ![]string {
	mut files := []string{}
	collect_files(dir, '', mut files)!
	files.sort()
	return files
}

fn collect_files(dir string, prefix string, mut files []string) ! {
	for name in os.ls(dir)! {
		path := os.join_path(dir, name)
		if os.is_dir(path) {
			collect_files(path, '${prefix}${name}/', mut files)!
		} else {
			files << prefix + name
		}
	}
}

fn copy_file(from string, to string) ! {
	os.mkdir_all(os.dir(to))!
	os.write_bytes(to, os.read_bytes(from)!)!
}

fn compare_dirs(expected string, actual string) ![]string {
	expected_files := list_files(expected)!
	actual_files := if os.is_dir(actual) { list_files(actual)! } else { []string{} }
	mut changes := []string{}
	for file in expected_files {
		if file !in actual_files {
			changes << 'added:   ${file}'
		} else if os.read_bytes(os.join_path(expected, file))! != os.read_bytes(os.join_path(actual,
			file))! {
			changes << 'changed: ${file}'
		}
	}
	for file in actual_files {
		if file !in expected_files {
			changes << 'removed: ${file}'
		}
	}
	return changes
}

// replace_testdata copies the new data next to the old one before swapping
// them, so that a failed copy leaves the current data intact.
fn replace_testdata(expected string) ! {
	staged := testdata_dir + '.new'
	if os.exists(staged) {
		os.rmdir_all(staged)!
	}
	for file in list_files(expected)! {
		copy_file(os.join_path(expected, file), os.join_path(staged, file))!
	}
	if os.exists(testdata_dir) {
		os.rmdir_all(testdata_dir)!
	}
	os.mv(staged, testdata_dir)!
}
