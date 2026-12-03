#!/usr/bin/env bash

# Checks the Civet files the Civet converter generated. The Civet files are the TypeScript converter's output as Civet
# modules (one module per class, ES module imports between them), so a project is checked like TypeScript: the hand
# written runtime (the java.* classes), the Civet sources of the dependencies (META-INF/civet/src of their jars) and this
# project are copied to one tree, planned_language_build/civet/civetcheck.mjs compiles every .civet file with the Civet
# compiler (C:/civet) to TypeScript beside it, and tsc (TypeScript in C:/node) type checks the whole tree. A Civet syntax
# error or a TypeScript error (a missing module, name, member or type, a wrong argument count or type) in a file of this
# project fails the module; errors of dependency files are only counted by their own module.
# This project's sources are written to <output>/src.
# Arguments: source_dir output_dir object_dir dependency_dir runtime_dir compiler "flags" artifactId fail_on_error
# compiler: node.exe; flags: the check's timeout in seconds

set -uo pipefail

export PATH="/usr/local/bin:/usr/bin:/bin:$PATH"
export LC_ALL=C

source_dir="$(cygpath -u "$1")"
output_dir="$(cygpath -u "$2")"
object_dir="$(cygpath -u "$3")"
dependency_dir="$(cygpath -u "$4")"
runtime_dir="$(cygpath -u "$5")"
compiler="$(cygpath -u "$6")"
read -r -a compiler_flags <<< "$7"
artifact="$8"
fail_on_error="${9:-true}"
# the flag plus 600 s for each of the Civet compile and tsc (Tier 3: a game module's tree is thousands of files)
check_seconds="$(( ${compiler_flags[0]:-120} + 600 ))"
checker="G:/mnt/bc/mydev/work/allbinary_src/JavaAsXmlToLanguageLibraryM/planned_language_build/civet/civetcheck.mjs"
tsc="C:/node/node_modules/typescript/bin/tsc"

if [ ! -d "$source_dir" ]; then
    echo "No Civet sources: $source_dir"
    exit 0
fi
rm -rf "$output_dir" "$object_dir"
tree="$object_dir/tree"
mkdir -p "$output_dir/src" "$output_dir/modules/$artifact" "$tree"
cp -R "$source_dir/." "$output_dir/src/"
# The sources again under modules/<artifactId>: all dependency jars are unpacked into one folder, so a class two modules
# have (a platform variant and its No*/Null*/None* stub) is only told apart there
cp -R "$source_dir/." "$output_dir/modules/$artifact/"
cp -R "$runtime_dir/." "$tree/"
if [ -d "$dependency_dir/src" ]; then
    cp -R "$dependency_dir/src/." "$tree/"
fi
# A file more dependency modules have: the one of a module that is not a No*/Null*/None* stub, else the one with more
# members (a superset satisfies code written against the smaller one), as for CoffeeScript and Goose
if [ -d "$dependency_dir/modules" ]; then
    perl -e '
        use strict;
        my ($modules, $target) = @ARGV;
        my %candidates;
        opendir(my $dir, $modules) or exit 0;
        my @names = sort grep { !/^\./ && -d "$modules/$_" } readdir($dir);
        closedir($dir);
        for my $module (@names) {
            my @stack = ("");
            while (@stack) {
                my $relative = shift @stack;
                my $path = $relative eq "" ? "$modules/$module" : "$modules/$module/$relative";
                if (-d $path) {
                    opendir(my $sub, $path) or next;
                    push @stack, map { $relative eq "" ? $_ : "$relative/$_" } grep { !/^\./ } readdir($sub);
                    closedir($sub);
                } elsif ($relative =~ /\.civet$/) {
                    push @{$candidates{$relative}}, $module;
                }
            }
        }
        sub stub { return $_[0] =~ /^(No|Null|None)[A-Z]/ ? 1 : 0; }
        sub members {
            my ($file) = @_;
            open(my $in, "<", $file) or return 0;
            my $count = 0;
            while (my $line = <$in>) { $count++ if $line =~ /^\s*(public|protected|private)\s/; }
            close($in);
            return $count;
        }
        for my $relative (sort keys %candidates) {
            my @list = @{$candidates{$relative}};
            next if @list < 2;
            my $best = $list[0];
            for my $module (@list[1..$#list]) {
                my ($a, $b) = (stub($best), stub($module));
                if ($a != $b) {
                    $best = $module if $a;
                } elsif (members("$modules/$module/$relative") > members("$modules/$best/$relative")) {
                    $best = $module;
                }
            }
            print "Civet duplicate file $relative: using $best (of @list)\n";
            system("cp", "$modules/$best/$relative", "$target/$relative");
            # its compiled TypeScript goes with it (or none, so civetcheck.mjs compiles the chosen file)
            (my $ts = $relative) =~ s/\.civet$/.ts/;
            if (-f "$modules/$best/$ts") { system("cp", "$modules/$best/$ts", "$target/$ts"); } else { unlink("$target/$ts"); }
        }
    ' "$dependency_dir/modules" "$tree"
fi
cp -R "$source_dir/." "$tree/"
echo "Civet files: $(find "$source_dir" -type f -name '*.civet' | wc -l)"

# A deep project folder plus a deep package can pass the Windows 260 character path limit, so the check runs in a short
# temporary copy of the tree
short_tree="$(mktemp -d /tmp/civetXXXXXX)"
trap 'rm -rf "$short_tree"' EXIT
cp -R "$tree/." "$short_tree/"
(cd "$source_dir" && find . -type f -name '*.civet' | sed 's|^\./||') > "$short_tree/jown.txt"

errors=0
# Civet: every .civet file to TypeScript (exit 3 when a project file does not compile)
compiled="$(timeout "$check_seconds" "$compiler" --max-old-space-size=3072 "$checker" "$(cygpath -m "$short_tree")" "$(cygpath -m "$short_tree/jown.txt")" < /dev/null 2>&1)"
civet_status=$?
echo "$compiled" | head -40
if [ "$civet_status" != "0" ]; then
    errors=$((errors + 1))
fi
# The TypeScript of this project's files goes into the jar beside the .civet files (src and modules/<artifactId>), so the
# check of a dependent project reuses it instead of compiling every dependency file again
while IFS= read -r own_file; do
    own_ts="${own_file%.civet}.ts"
    if [ -f "$short_tree/$own_ts" ]; then
        cp "$short_tree/$own_ts" "$output_dir/src/$own_ts"
        cp "$short_tree/$own_ts" "$output_dir/modules/$artifact/$own_ts"
    fi
done < "$short_tree/jown.txt"

# tsc: the whole tree as one program; only diagnostics of this project's files count
cat > "$short_tree/tsconfig.json" <<'EOF'
{
  "compilerOptions": {
    "target": "es2022",
    "module": "esnext",
    "moduleResolution": "bundler",
    "lib": ["es2023", "dom"],
    "types": [],
    "strict": false,
    "noImplicitAny": false,
    "skipLibCheck": true,
    "noEmit": true
  },
  "include": ["**/*.ts"]
}
EOF
# TypeScript 7 tsc is a Go program: a soft heap limit keeps it under the 4 GB per process rule
(cd "$short_tree" && GOMEMLIMIT=3GiB timeout "$check_seconds" "$compiler" "$tsc" -p tsconfig.json --pretty false < /dev/null > jtsc.txt 2>&1)
tsc_status=$?
sed 's|\.civet$|.ts|' "$short_tree/jown.txt" > "$short_tree/jownts.txt"
# A diagnostic line starts with the file path relative to the tree: path(line,col): error TSnnnn: message
own_diagnostics="$(perl -e '
    my ($ownList, $diagnostics) = @ARGV;
    open(my $in, "<", $ownList) or exit 0;
    my %own = map { chomp; ($_ => 1) } <$in>;
    close($in);
    open($in, "<", $diagnostics) or exit 0;
    while (my $line = <$in>) {
        $line =~ s/\r//;
        if ($line =~ /^([^(]+)\(\d+,\d+\): error TS\d+/ && $own{$1}) { print "Civet TypeScript: $line"; }
    }
' "$short_tree/jownts.txt" "$short_tree/jtsc.txt")"
own_count=0
[ -n "$own_diagnostics" ] && own_count="$(echo "$own_diagnostics" | wc -l)"
all_count="$(grep -c -E '\): error TS[0-9]+' "$short_tree/jtsc.txt")"
echo "$own_diagnostics" | head -60
echo "Civet tsc: $own_count project errors ($all_count in the whole tree, tsc exit $tsc_status)"
cp "$short_tree/jtsc.txt" "$object_dir/tsc.txt"
errors=$((errors + own_count))
# tsc exits 1 or 2 when it reports errors (dependency errors are not counted); another exit, or 1/2 without a
# diagnostic (a crash, a timeout, a bad tsconfig), fails the module
if [ "$tsc_status" != "0" ] && { [ "$all_count" = "0" ] || { [ "$tsc_status" != "1" ] && [ "$tsc_status" != "2" ]; }; }; then
    echo "Civet tsc failed (exit $tsc_status):"
    head -20 "$short_tree/jtsc.txt"
    errors=$((errors + 1))
fi
if [ "$errors" = "0" ]; then
    echo "Civet checked: $artifact"
    exit 0
fi
echo "Civet errors: $errors (Civet exit $civet_status, TypeScript project errors $own_count)"
echo "Civet build failed: $artifact" >&2
if [ "$fail_on_error" = "true" ]; then
    exit 1
fi
exit 0
