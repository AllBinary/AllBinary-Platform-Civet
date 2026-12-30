#!/usr/bin/env bash

# Checks the Civet files the Civet converter generated. The Civet files are the TypeScript converter's output as Civet
# modules (one module per class, ES module imports between them), so a project is checked like TypeScript: the hand
# written runtime (the java.* classes), the Civet sources of the dependencies (META-INF/civet/src of their jars) and this
# project are copied to one tree, planned_language_build/civet/civetcheck.mjs compiles every .civet file with the Civet
# compiler (C:/civet) to TypeScript beside it, and tsc (TypeScript in C:/node) type checks the whole tree. A Civet syntax
# error or a TypeScript error (a missing module, name, member or type, a wrong argument count or type) in a file of this
# project fails the module; errors of dependency files are only counted by their own module.
# Civet integration s1 (2026-12-27, the CoffeeScript / ClojureScript integration check standard):
# - fail_on_error is ignored: a failed check always fails the module.
# - a file more dependency modules have is chosen by the Java class path order of this module's Java counterpart
#   (java-classpath-order.txt in the module folder) by planned_language_build/civet/CivetDuplicatePick.java; a missing order
#   file, an unresolved or empty Java class path with duplicates, or an old jar layout fails the module
#   ("Civet duplicate fallback").
# - civetcheck.mjs gets a random key (a new one per module build) and must end its output with "Civet check key: <key>"
#   after the coverage line "Civet compiled: ... (project N of N, ...)" with N = this project's .civet file count.
# - tsc runs with --listFiles: every one of this project's N TypeScript files must be in the type checked program
#   ("Civet tsc coverage: N of N project files in the program"), else the module fails.
# - civet-external-modules.txt (runtime project only): a "Cannot find module" of a listed module is not counted.
# - no sources: a pom whose source folder holds no .civet file fails the module (it checked nothing); a missing source
#   folder passes only for a resource-only module (its Java counterpart folder exists with no .java file).
# This project's sources are written to <output>/src.
# Arguments: source_dir output_dir object_dir dependency_dir runtime_dir compiler "flags" artifactId fail_on_error [check_mode]
# check_mode (optional, Civet integration s5 2026-12-28): "syntax" checks the Civet compile only (every project file
# compiles, coverage and key lines as always) and does not run tsc; only the swt win32 library module sets it (the
# TypeScript integration, Tier 0, does not build or type check that module; the web language precedent CoffeeScript /
# LiveScript / ClojureScript / Squint compiles it without a type check). Every other module: full tsc.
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
# the flag plus 600 s for each of the Civet compile and tsc (Tier 3: a game module's tree is thousands of files)
check_seconds="$(( ${compiler_flags[0]:-120} + 600 ))"
civet_build="G:/mnt/bc/mydev/work/allbinary_src/JavaAsXmlToLanguageLibraryM/planned_language_build/civet"
checker="$civet_build/civetcheck.mjs"
picker="$civet_build/CivetDuplicatePick.java"
tsc="C:/node/node_modules/typescript/bin/tsc"

failed() {
    echo "Civet errors: $1"
    echo "Civet build failed: $artifact" >&2
    exit 1
}

if [ ! -d "$source_dir" ]; then
    # A resource-only module (the game image and sound resource jars) has no source folder because its Java counterpart
    # has no Java source: that passes (the CoffeeScript / LiveScript / ClojureScript precedent "No <language> sources"),
    # but only when the Java counterpart module folder exists and holds no .java file under src/main/java
    module_base="$(dirname "$(dirname "$(dirname "$source_dir")")")"
    java_base="$(echo "$module_base" | sed -E \
        -e 's|/workingcivet/|/working/|' -e 's|/workcivet/|/work/|' \
        -e 's|/working_thirdpartycivet/|/working_thirdparty/|' \
        -e 's|/AllBinary-Platform-Integrationcivet/|/AllBinary-Platform-Integration/|' \
        -e 's|Civet(M\|P)$|\1|' -e 's|Civet$||')"
    if [ "$java_base" = "$module_base" ] || [ ! -d "$java_base" ]; then
        echo "No Civet sources: $source_dir"
        failed "no source folder $source_dir and no Java counterpart folder ($java_base)"
    fi
    java_count="$(find "$java_base/src/main/java" -type f -name '*.java' 2>/dev/null | wc -l)"
    if [ "$java_count" != "0" ]; then
        echo "No Civet sources: $source_dir"
        failed "no source folder $source_dir but the Java counterpart $java_base has $java_count .java files"
    fi
    echo "No Civet sources: $source_dir (Java counterpart $java_base has no Java source: resource-only module)"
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
# A file more dependency modules have: the copy of the module first on the Java class path (CivetDuplicatePick.java)
module_dir="$(dirname "$(dirname "$object_dir")")"
order_file="$module_dir/java-classpath-order.txt"
echo "Civet order file: $( [ -f "$order_file" ] && echo own || echo missing ) $order_file"
java -Xmx512m "$picker" "$(cygpath -m "$dependency_dir/modules")" "$(cygpath -m "$order_file")" "$(cygpath -m "$tree")" "$(cygpath -m "$dependency_dir/src")" > "$object_dir/duplicates.raw" 2>&1 < /dev/null
picker_status=$?
tr -d '\r' < "$object_dir/duplicates.raw" > "$object_dir/duplicates.out"
grep -E '^Civet duplicate' "$object_dir/duplicates.out" | head -300
fallbacks="$(grep -c -E '^Civet duplicate fallback' "$object_dir/duplicates.out")"
if [ "$picker_status" != "0" ] || [ "$(grep -c -E '^Civet duplicates: ' "$object_dir/duplicates.out")" != "1" ]; then
    head -20 "$object_dir/duplicates.out"
    failed "duplicate pick exit $picker_status"
fi
if [ "$fallbacks" != "0" ]; then
    failed "$fallbacks duplicate fallbacks"
fi
cp -R "$source_dir/." "$tree/"
own_total="$(find "$source_dir" -type f -name '*.civet' | wc -l)"
echo "Civet files: $own_total"
if [ "$own_total" = "0" ]; then
    failed "no .civet file in $source_dir"
fi
# Civet integration s6 (2026-12-29, marker audit): the converter's fallback writes an "Otherwise - <kind> - <JavaType>"
# comment where it could not convert the Java (the code is dropped). A project file with such a marker fails the module,
# in the full and the syntax only mode alike.
markers="$(cd "$source_dir" && grep -rlI --include='*.civet' -e 'Otherwise - ' . 2>/dev/null | sed 's|^\./||')"
if [ -n "$markers" ]; then
    echo "$markers" | head -20 | sed 's/^/Civet unconverted Java marker: /'
    failed "$(echo "$markers" | wc -l) project files with an 'Otherwise - ' unconverted Java marker"
fi
echo "Civet unconverted Java markers: 0"

# A deep project folder plus a deep package can pass the Windows 260 character path limit, so the check runs in a short
# temporary copy of the tree
short_tree="$(mktemp -d /tmp/civetXXXXXX)"
trap 'rm -rf "$short_tree"' EXIT
cp -R "$tree/." "$short_tree/"
(cd "$source_dir" && find . -type f -name '*.civet' | sed 's|^\./||') > "$short_tree/jown.txt"

# Civet: every .civet file to TypeScript (exit 3 when a project file does not compile); the output must end with the key
key="$(head -c 16 /dev/urandom | od -An -tx1 | tr -d ' \n')"
timeout "$check_seconds" "$compiler" --max-old-space-size=3072 "$checker" "$(cygpath -m "$short_tree")" "$(cygpath -m "$short_tree/jown.txt")" "$key" < /dev/null > "$object_dir/civet.raw" 2>&1
civet_status=$?
tr -d '\r' < "$object_dir/civet.raw" > "$object_dir/civet.out"
grep -v -x -E 'Civet check key: [0-9a-f]{32}' "$object_dir/civet.out" | head -40
coverage="$(grep -x -E 'Civet compiled: [0-9]+ of [0-9]+ files \(project [0-9]+ of [0-9]+, dependency failures [0-9]+, dependency \.ts reused [0-9]+\)' "$object_dir/civet.out")"
last="$(tail -n 1 "$object_dir/civet.out")"
echo "Civet last check line: [$last] [$artifact]"
if [ "$civet_status" != "0" ]; then
    failed "Civet compile exit $civet_status"
fi
if [ "$last" != "Civet check key: $key" ] || [ "$(echo "$coverage" | grep -c .)" != "1" ]; then
    failed "Civet compile output does not end with the key line or has no single coverage line"
fi
project="${coverage#*(project }"
project_done="${project%% of *}"
project_listed="${project#* of }"; project_listed="${project_listed%%,*}"
if [ "$project_done" != "$own_total" ] || [ "$project_listed" != "$own_total" ]; then
    failed "Civet compiled project $project_done of $project_listed, the project has $own_total files"
fi
# The TypeScript of this project's files goes into the jar beside the .civet files (src and modules/<artifactId>), so the
# check of a dependent project reuses it instead of compiling every dependency file again
own_ts=0
while IFS= read -r own_file; do
    own_file_ts="${own_file%.civet}.ts"
    if [ -f "$short_tree/$own_file_ts" ]; then
        cp "$short_tree/$own_file_ts" "$output_dir/src/$own_file_ts"
        cp "$short_tree/$own_file_ts" "$output_dir/modules/$artifact/$own_file_ts"
        own_ts=$((own_ts + 1))
    fi
done < "$short_tree/jown.txt"
if [ "$own_ts" != "$own_total" ]; then
    failed "$own_ts TypeScript files for $own_total project files"
fi

if [ "${10:-}" = "syntax" ]; then
    echo "Civet check mode: syntax ($own_total project files compiled by Civet; no tsc type check)"
    echo "Civet checked: $artifact ($own_total files compiled, syntax only, key ok)"
    exit 0
fi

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
(cd "$short_tree" && GOMEMLIMIT=3GiB timeout "$check_seconds" "$compiler" "$tsc" -p tsconfig.json --pretty false --listFiles < /dev/null > jtsc.raw 2>&1)
tsc_status=$?
tr -d '\r' < "$short_tree/jtsc.raw" > "$short_tree/jtsc.txt"
sed 's|\.civet$|.ts|' "$short_tree/jown.txt" > "$short_tree/jownts.txt"
# --listFiles prints every file of the program as an absolute path: this project's files must all be there
in_program="$(perl -e '
    my ($ownList, $listing, $root) = @ARGV;
    $root =~ s|\\|/|g; $root = lc($root); $root .= "/" unless $root =~ m|/$|;
    open(my $in, "<", $listing) or exit 0;
    my %listed;
    while (my $line = <$in>) {
        chomp $line; $line =~ s|\\|/|g;
        my $l = lc($line);
        if (index($l, $root) == 0) { $listed{substr($l, length($root))} = 1; }
    }
    close($in);
    open($in, "<", $ownList) or exit 0;
    my ($n, $m) = (0, 0);
    while (my $f = <$in>) { chomp $f; next if $f eq ""; $n++; $m++ if $listed{lc($f)}; }
    print "$m of $n\n";
' "$short_tree/jownts.txt" "$short_tree/jtsc.txt" "$(cygpath -m "$short_tree")")"
echo "Civet tsc coverage: $in_program project files in the program"
# A diagnostic line starts with the file path relative to the tree: path(line,col): error TSnnnn: message
# civet-external-modules.txt in the module folder (only the runtime project J2SEForCivetLibraryCivetM has one): modules
# the project imports that are not in its own tree but in every tree that uses it (the runtime's java.lang.Class imports
# org/allbinary/util/BasicArrayListD of the converted code). A "Cannot find module" (TS2307) of exactly such a module,
# resolved from the importing file, is listed as "Civet external module" and not counted; every other diagnostic counts.
external_file="$module_dir/civet-external-modules.txt"
own_diagnostics="$(perl -e '
    my ($ownList, $diagnostics, $externalList) = @ARGV;
    open(my $in, "<", $ownList) or exit 0;
    my %own = map { chomp; ($_ => 1) } <$in>;
    close($in);
    my %external;
    if (open(my $ext, "<", $externalList)) {
        while (my $e = <$ext>) { $e =~ s/\r?\n$//; $e =~ s/^\s+|\s+$//g; next if $e eq "" || $e =~ /^#/; $external{$e} = 1; }
        close($ext);
    }
    open($in, "<", $diagnostics) or exit 0;
    while (my $line = <$in>) {
        next unless $line =~ /^([^(]+)\(\d+,\d+\): error TS(\d+)/ && $own{$1};
        my ($file, $code) = ($1, $2);
        if ($code eq "2307" && %external && $line =~ /Cannot find module \x27([^\x27]+)\x27/) {
            my @path = split(m|/|, $file); pop @path;
            for my $part (split(m|/|, $1)) {
                if ($part eq "..") { pop @path; } elsif ($part ne ".") { push @path, $part; }
            }
            my $module = join("/", @path);
            if ($external{$module}) { print STDERR "Civet external module: $line"; next; }
        }
        print "Civet TypeScript: $line";
    }
' "$short_tree/jownts.txt" "$short_tree/jtsc.txt" "$external_file" 2> "$object_dir/external.txt")"
own_count=0
[ -n "$own_diagnostics" ] && own_count="$(echo "$own_diagnostics" | wc -l)"
if [ -s "$object_dir/external.txt" ]; then
    cat "$object_dir/external.txt"
fi
echo "Civet external module lines: $(grep -c . "$object_dir/external.txt") ($( [ -f "$external_file" ] && echo "list $external_file" || echo "no list"))"
all_count="$(grep -c -E '\): error TS[0-9]+' "$short_tree/jtsc.txt")"
echo "$own_diagnostics" | head -60
echo "Civet tsc: $own_count project errors ($all_count in the whole tree, tsc exit $tsc_status)"
grep -v -E '^[A-Za-z]:[\\/]' "$short_tree/jtsc.txt" > "$object_dir/tsc.txt"
errors="$own_count"
if [ "$in_program" != "$own_total of $own_total" ]; then
    echo "Civet tsc coverage failed: $in_program (project files $own_total)"
    errors=$((errors + 1))
fi
# tsc exits 1 or 2 when it reports errors (dependency errors are not counted); another exit, or 1/2 without a
# diagnostic (a crash, a timeout, a bad tsconfig), fails the module
if [ "$tsc_status" != "0" ] && { [ "$all_count" = "0" ] || { [ "$tsc_status" != "1" ] && [ "$tsc_status" != "2" ]; }; }; then
    echo "Civet tsc failed (exit $tsc_status):"
    grep -v -E '^[A-Za-z]:[\\/]' "$short_tree/jtsc.txt" | head -20
    errors=$((errors + 1))
fi
if [ "$errors" = "0" ]; then
    echo "Civet checked: $artifact ($own_total files compiled and type checked, key ok)"
    exit 0
fi
failed "$errors (TypeScript project errors $own_count)"
