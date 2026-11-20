function wt --description "🌳 Git work-tree task manager"
    # ── Configuration via env vars ────────────────────────────────────
    # WT_ROOT          - project root (default: auto-detect from git)
    # WT_WORKTREE_DIR  - worktree directory name (default: ".worktrees")

    set -l cmd $argv[1]
    set -e argv[1]

    # ── Find project root ─────────────────────────────────────────────
    # Use git-common-dir (not --show-toplevel): inside a linked worktree,
    # show-toplevel is the worktree path and would break .worktrees resolution; dirname of common-dir is main repo
    set -l root_dir $WT_ROOT
    if test -z "$root_dir"
        set -l git_common (git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)
        if test -n "$git_common"
            set root_dir (dirname $git_common)
        else
            set root_dir (git rev-parse --show-toplevel 2>/dev/null)
        end
    end
    if test -z "$root_dir"
        echo "🚫 not in a git repository (set WT_ROOT to override)" >&2
        return 1
    end

    set -l worktree_dir "$root_dir/$WT_WORKTREE_DIR"
    if test -z "$WT_WORKTREE_DIR"
        set worktree_dir "$root_dir/.worktrees"
    end

    # Shorthand: wt <name> [base-branch] → start
    if begin
            test -n "$cmd"
            and not contains -- $cmd create c list ls l status s report r done d kill k open reattach o help -h --help
        end
        __wt_create $root_dir $worktree_dir $cmd $argv
        return
    end

    switch "$cmd"
        case create c
            __wt_create $root_dir $worktree_dir $argv
        case list ls l
            __wt_list $root_dir
        case status s
            __wt_status $root_dir $worktree_dir
        case report r
            __wt_report $root_dir
        case done d
            set -l tn $argv[1]
            if test -n "$tn"
                __wt_done $root_dir $worktree_dir $tn
            else
                set -l inferred (__wt_infer_name $worktree_dir)
                if test -n "$inferred"
                    __wt_done $root_dir $worktree_dir $inferred
                else
                    __wt_done_interactive $root_dir $worktree_dir
                end
            end
        case kill k
            if test -n "$argv[1]"
                __wt_kill $root_dir $worktree_dir $argv[1]
            else
                __wt_kill_interactive $root_dir $worktree_dir
            end
        case open reattach o
            set -l tn $argv[1]
            if test -n "$tn"
                __wt_open $root_dir $worktree_dir $tn
            else
                __wt_open_interactive $root_dir $worktree_dir
            end
        case '' help -h --help
            echo "wt - git worktree task manager"
            echo ""
            echo "Usage: wt <name> [base-branch] | wt <command> [args]"
            echo ""
            echo -e "  <name> [branch]         Shortcut for create"
            echo ""
            echo "Commands:"
            echo -e "  \e[1mc\e[0mreate <name> [branch]  Create worktree from branch (default: current branch)"
            echo -e "  \e[1ml\e[0ms                      List git worktrees with last commit date"
            echo -e "  \e[1ms\e[0mtatus                  Branch, dirty files, and sync vs origin for each task worktree"
            echo -e "  \e[1mre\e[0mport                 Show whether each worktree's commits are merged into current branch"
            echo -e "  \e[1md\e[0mone [name]             Merge into main and remove task worktree; no name outside worktree → fzf"
            echo -e "  \e[1mk\e[0mill [name]             Abandon worktree(s); no name + fzf → multi-select interactively"
            echo -e "  \e[1mo\e[0mpen [name]             cd into existing task worktree; no name outside worktree → tv/fzf"
        case '*'
            echo "🚫 unknown command '$cmd'" >&2
            return 1
    end
end

# Infer task name from cwd when inside $worktree_dir/<name>[/...]
function __wt_infer_name -a worktree_dir
    set -l wt (realpath $worktree_dir 2>/dev/null)
    test -n "$wt"; or return
    set -l cwd (realpath $PWD 2>/dev/null)
    test -n "$cwd"; or return
    set -l prefix "$wt/"
    string match -q "$prefix*" "$cwd"; or return
    set -l rest (string replace "$prefix" "" "$cwd")
    test -n "$rest"; or return
    echo (string split / $rest)[1]
end

# ── wt create <name> [base-branch] ────────────────────────────────────
function __wt_create -a root_dir worktree_dir
    set -l name $argv[3]
    set -l base_branch $argv[4]
    set -l explicit_base 1
    if test -z "$base_branch"
        set explicit_base 0
        set base_branch (git -C $root_dir rev-parse --abbrev-ref HEAD 2>/dev/null)
        test -z "$base_branch"; and set base_branch main
    end

    # ponytail: names starting with '-' are flags (e.g. `wt create -h`), never worktrees
    if test -z "$name"; or string match -q -- '-*' $name
        echo "usage: wt create <name> [base-branch]" >&2
        return 1
    end

    set -l wtdir "$worktree_dir/$name"
    set -l task_branch "task/$name"

    mkdir -p $worktree_dir

    if test -d "$wtdir"
        echo "🚫 worktree '$name' already exists at $wtdir" >&2
        return 1
    end

    # Create task branch from base branch if it doesn't exist
    if not git -C $root_dir rev-parse --verify "$task_branch" &>/dev/null
        echo "creating branch '$task_branch' from '$base_branch'..."
        if test $explicit_base -eq 1
            # User named this branch explicitly — prefer the up-to-date remote tip.
            git -C $root_dir fetch origin "$base_branch" 2>/dev/null; or true
            git -C $root_dir branch "$task_branch" "origin/$base_branch" 2>/dev/null
            or git -C $root_dir branch "$task_branch" "$base_branch"
        else
            # Defaulted from current HEAD — branch from local tip, not a possibly-stale origin.
            git -C $root_dir branch "$task_branch" "$base_branch"
        end
    else
        echo "branch '$task_branch' already exists"
    end

    echo "💾 Creating worktree '$name'..."
    git -C $root_dir worktree add "$wtdir" "$task_branch"

    # Persist the base branch so `wt done` merges back to the right place.
    # Keep it untracked: exclude so it never shows as dirty / must-commit.
    echo $base_branch >"$wtdir/.wt-base"
    set -l wt_git_dir (git -C $wtdir rev-parse --git-dir 2>/dev/null)
    if test -n "$wt_git_dir"
        mkdir -p "$wt_git_dir/info"
        set -l exclude_file "$wt_git_dir/info/exclude"
        if not contains -- .wt-base (cat "$exclude_file" 2>/dev/null)
            echo '.wt-base' >>"$exclude_file"
        end
    end

    echo "🌳 Worktree created: $name (branch: $task_branch, base: $base_branch)"
    cd $wtdir
    set -l agent (__wt_pick_agent)
    if test -n "$agent"
        echo "🤖 Launching $agent..."
        $agent
    end
end

# ── agent picker ──────────────────────────────────────────────────────
function __wt_pick_agent
    set -l candidates pi copilot claude hermes cursor
    set -l available
    for c in $candidates
        # type -q finds fish functions as well as PATH binaries
        type -q $c; and set available $available $c
    end

    if test (count $available) -eq 0
        return 1
    end

    # Put DEFAULT_AGENT first when it's in the available set
    if set -q DEFAULT_AGENT; and contains -- $DEFAULT_AGENT $available
        set -l ordered $DEFAULT_AGENT
        for a in $available
            test "$a" = "$DEFAULT_AGENT"; or set ordered $ordered $a
        end
        set available $ordered
    end

    if type -q fzf; and test (count $available) -gt 1
        set -l picked (printf '%s\n' $available | fzf \
            --header='Launch agent (esc to skip):' \
            --prompt='agent> ')
        test $status -eq 0; and test -n "$picked"; or return 1
        echo $picked
    else
        echo $available[1]
    end
end

# ── wt list / ls ──────────────────────────────────────────────────────
function __wt_list -a root_dir
    set -l wt_path
    set -l wt_bare 0
    set -l displays
    set -l commits
    set -l width 0

    for line in (git -C $root_dir worktree list --porcelain)
        if test -z "$line"
            set -l display
            set -l commit
            __wt_list_collect $root_dir $wt_path $wt_bare | read -d \t -l display commit
            set wt_path
            set wt_bare 0
            if test -n "$display"
                set displays $displays $display
                set commits $commits $commit
                set -l len (string length -- $display)
                if test $len -gt $width
                    set width $len
                end
            end
            continue
        end

        set -l key (string split -f 1 ' ' -- $line)
        switch $key
            case worktree
                set wt_path (string replace -r '^worktree ' '' -- $line)
            case bare
                set wt_bare 1
        end
    end

    # Porcelain may omit a trailing blank line after the last record
    if test -n "$wt_path"
        set -l display
        set -l commit
        __wt_list_collect $root_dir $wt_path $wt_bare | read -d \t -l display commit
        if test -n "$display"
            set displays $displays $display
            set commits $commits $commit
            set -l len (string length -- $display)
            if test $len -gt $width
                set width $len
            end
        end
    end

    for i in (seq (count $displays))
        printf '%-*s  %s\n' $width $displays[$i] $commits[$i]
    end
end

# Prints: <display>\t<commit-or-bare-label>
function __wt_list_collect -a root_dir wt_path wt_bare
    test -n "$wt_path"; or return
    # Skip the primary checkout — only linked worktrees belong in this list
    test "$wt_path" = "$root_dir"; and return

    set -l display $wt_path
    if string match -q -- "$root_dir/*" $wt_path
        set display (string replace -- "$root_dir/" '' $wt_path)
    end

    if test "$wt_bare" = 1
        printf '%s\t%s\n' $display '(bare)'
        return
    end

    set -l commit (git -C $wt_path log -1 --color=always --pretty=format:"%C(yellow)%h %C(cyan)%ad%Creset %C(auto)%s" --date=format:'%Y-%m-%d' 2>/dev/null)
    if test -z "$commit"
        set commit '(no commits)'
    end
    printf '%s\t%s\n' $display $commit
end

# ── wt status ─────────────────────────────────────────────────────────
function __wt_status -a root_dir worktree_dir
    echo "🌳🌳🌳 Task worktrees 🌳🌳🌳"
    for wt in $worktree_dir/*/
        test -d "$wt"; or continue
        set -l name (basename $wt)
        set -l branch (git -C $wt rev-parse --abbrev-ref HEAD 2>/dev/null; or echo "?")
        set -l dirty (__wt_dirty_lines $wt | wc -l)

        # Compare to: configured upstream, else origin/<branch> when that ref exists,
        # else an integration ref (topic never pushed → origin/<branch> missing).
        set -l cmp ''
        set -l cmp_human ''
        set -l cmp_is_topic 0
        if git -C $wt rev-parse --verify '@{upstream}' &>/dev/null
            set cmp '@{upstream}'
            set cmp_human (git -C $wt rev-parse --abbrev-ref '@{upstream}')
            set cmp_is_topic 1
        else if git -C $wt rev-parse --verify "origin/$branch" &>/dev/null
            set cmp "origin/$branch"
            set cmp_human "origin/$branch"
            set cmp_is_topic 1
        else
            for cand in origin/main origin/master main master
                if git -C $wt rev-parse --verify $cand &>/dev/null
                    set cmp $cand
                    set cmp_human $cand
                    break
                end
            end
        end

        echo "  $name"
        echo "    branch:  $branch"
        echo "    dirty:   $dirty file(s)"
        if test -z "$cmp"
            echo "    origin:  could not compare (no upstream, no origin/$branch, no main/master ref)"
        else
            set -l ahead (git -C $wt rev-list --count "$cmp"..HEAD 2>/dev/null; or echo "?")
            set -l behind (git -C $wt rev-list --count HEAD.."$cmp" 2>/dev/null; or echo "?")
            if test "$ahead" = "?" -o "$behind" = "?"
                echo "    origin:  could not compare to $cmp_human"
            else
                echo "    commits: $ahead ahead, $behind behind (vs $cmp_human)"
                if test "$cmp_is_topic" -eq 0
                    echo "    origin:  no origin/$branch yet (local only)"
                end
            end
        end
        echo ""
    end
end

# ── wt report ─────────────────────────────────────────────────────────
function __wt_report -a root_dir
    set -l current_ref (git rev-parse HEAD 2>/dev/null)
    if test -z "$current_ref"
        echo "🚫 could not determine current branch" >&2
        return 1
    end

    set -l current_branch (git rev-parse --abbrev-ref HEAD 2>/dev/null)
    if test "$current_branch" = HEAD
        set current_branch (string sub -l 8 $current_ref)" (detached)"
    end

    set -l current_toplevel (git rev-parse --show-toplevel 2>/dev/null)

    echo "📋 Merge report — each worktree vs current branch: $current_branch"

    set -l wt_path
    set -l wt_head
    set -l wt_branch_ref
    set -l wt_bare 0

    set -l paths
    set -l branches
    set -l merge_statuses
    set -l dirty_notes
    set -l path_w 0
    set -l branch_w 0

    for line in (git -C $root_dir worktree list --porcelain)
        if test -z "$line"
            set -l path
            set -l branch
            set -l merge_status
            set -l dirty_note
            __wt_report_collect $root_dir $current_ref $current_branch $current_toplevel \
                $wt_path $wt_head $wt_branch_ref $wt_bare | read -d \t -l path branch merge_status dirty_note
            set wt_path
            set wt_head
            set wt_branch_ref
            set wt_bare 0
            if test -n "$path"
                set paths $paths $path
                set branches $branches $branch
                set merge_statuses $merge_statuses $merge_status
                set dirty_notes $dirty_notes $dirty_note
                set -l plen (string length -- $path)
                set -l blen (string length -- $branch)
                test $plen -gt $path_w; and set path_w $plen
                test $blen -gt $branch_w; and set branch_w $blen
            end
            continue
        end

        set -l key (string split -f 1 ' ' -- $line)
        switch $key
            case worktree
                set wt_path (string replace -r '^worktree ' '' -- $line)
            case HEAD
                set wt_head (string replace -r '^HEAD ' '' -- $line)
            case branch
                set wt_branch_ref (string replace -r '^branch ' '' -- $line)
            case bare
                set wt_bare 1
        end
    end

    # Porcelain may omit a trailing blank line after the last record
    if test -n "$wt_path"
        set -l path
        set -l branch
        set -l merge_status
        set -l dirty_note
        __wt_report_collect $root_dir $current_ref $current_branch $current_toplevel \
            $wt_path $wt_head $wt_branch_ref $wt_bare | read -d \t -l path branch merge_status dirty_note
        if test -n "$path"
            set paths $paths $path
            set branches $branches $branch
            set merge_statuses $merge_statuses $merge_status
            set dirty_notes $dirty_notes $dirty_note
            set -l plen (string length -- $path)
            set -l blen (string length -- $branch)
            test $plen -gt $path_w; and set path_w $plen
            test $blen -gt $branch_w; and set branch_w $blen
        end
    end

    if test (count $paths) -eq 0
        echo "  (no worktrees)"
        return
    end

    for i in (seq (count $paths))
        printf '%-*s  %-*s  %s%s\n' $path_w $paths[$i] $branch_w $branches[$i] $merge_statuses[$i] $dirty_notes[$i]
    end
end

# Prints: <path>\t<branch>\t<merge-status>\t<dirty-suffix>
function __wt_report_collect -a root_dir current_ref current_branch current_toplevel wt_path wt_head wt_branch_ref wt_bare
    test -n "$wt_path"; or return
    test "$wt_bare" = 1; and return

    set -l display $wt_path
    if string match -q -- "$root_dir/*" $wt_path
        set display (string replace -- "$root_dir/" '' $wt_path)
    end

    set -l branch "?"
    if test -n "$wt_branch_ref"
        set branch (string replace 'refs/heads/' '' $wt_branch_ref)
    else if test -n "$wt_head"
        set branch (string sub -l 8 $wt_head)" (detached)"
    end

    set -l wt_toplevel (git -C $wt_path rev-parse --show-toplevel 2>/dev/null)
    set -l is_current 0
    if test "$wt_toplevel" = "$current_toplevel"
        set is_current 1
    end

    set -l dirty (__wt_dirty_lines $wt_path | wc -l | string trim)
    set -l dirty_note ''

    set -l merge_status
    if test $is_current -eq 1
        set merge_status "(current)"
        if test "$dirty" != "0"
            set dirty_note "  🚨 $dirty uncommitted"
        end
    else
        set -l unmerged (git -C $root_dir rev-list --count "$current_ref..$wt_head" 2>/dev/null; or echo "?")
        if test "$unmerged" = "?"
            set merge_status "? could not compare"
            if test "$dirty" != "0"
                set dirty_note "  🚨 $dirty uncommitted"
            end
        else if test "$unmerged" = "0"
            if test "$dirty" = "0"
                set merge_status "✅ merged"
            else
                set merge_status "🚨 $dirty uncommitted"
            end
        else if test "$dirty" = "0"
            set merge_status "❌ $unmerged not merged"
        else
            set merge_status "❌ $unmerged not merged, $dirty uncommitted"
        end
    end

    printf '%s\t%s\t%s\t%s\n' $display $branch $merge_status $dirty_note
end

# Porcelain status lines excluding wt-internal metadata (.wt-base must not be committed).
function __wt_dirty_lines -a wtdir
    git -C $wtdir status --porcelain 2>/dev/null | string match -vr '(^|[[:space:]])\.wt-base$'
end

# ── wt done <name> (alias: d) ─────────────────────────────────────────
# Runs __wt_done_run with its output mirrored to /tmp/wt-done-<repo>-<name>.log.
# On merge conflict (status 2) the whole log is copied to the clipboard.
function __wt_done -a root_dir worktree_dir name
    set -l repo (basename $root_dir)
    set -g __wt_log /tmp/wt-done-$repo-(string replace -a / - -- "$name").log
    printf '' >$__wt_log

    __wt_done_run $root_dir $worktree_dir $name
    set -l rc $status

    set -l log $__wt_log
    set -e __wt_log
    if test $rc -eq 2
        echo "📝 log: $log" >&2
        if _clipboard_copy <$log
            echo "📋 conflict log copied to clipboard" >&2
        end
    end
    return $rc
end

# Mirror stdin to the terminal and append it to $__wt_log when logging is active
function __wt_tee
    if set -q __wt_log
        command tee -a $__wt_log
    else
        cat
    end
end

function __wt_done_run -a root_dir worktree_dir name
    set -l wtdir "$worktree_dir/$name"

    if test -z "$name"
        echo "usage: wt done [name]  (alias: d; name defaults when cwd is under .worktrees/<name>)" | __wt_tee >&2
        return 1
    end
    if not test -d "$wtdir"
        echo "🚫 worktree '$name' not found at $wtdir" | __wt_tee >&2
        return 1
    end

    set -l dirty (__wt_dirty_lines $wtdir)
    if test (count $dirty) -gt 0
        echo "🚫 worktree '$name' has uncommitted changes — commit or stash before finishing:" | __wt_tee >&2
        printf '%s\n' $dirty | __wt_tee >&2
        return 1
    end

    # wt done only ever merges/deletes task/$name. If something else is checked
    # out in the worktree (e.g. branched manually inside it), operating on
    # task/$name would silently ignore that work — refuse instead of proceeding.
    set -l task_branch "task/$name"
    set -l actual_branch (git -C $wtdir rev-parse --abbrev-ref HEAD 2>/dev/null)
    if test "$actual_branch" != "$task_branch"
        echo "🚫 worktree '$name' has '$actual_branch' checked out, not '$task_branch'" | __wt_tee >&2
        echo "   wt done only manages '$task_branch' — it will not merge or delete '$actual_branch'." | __wt_tee >&2
        echo "   Merge/rename '$actual_branch' manually (in $wtdir), then re-run wt done." | __wt_tee >&2
        return 1
    end

    echo "🎉 Finishing task: $name" | __wt_tee

    # cd to root_dir first so the shell's CWD survives worktree removal
    cd $root_dir
    or begin
        echo "🚫 could not cd to project root $root_dir" | __wt_tee >&2
        return 1
    end

    # 1. Detect the integration branch: stored metadata → remote HEAD → main → master
    set -l target_branch
    if test -f "$wtdir/.wt-base"
        set target_branch (string trim < "$wtdir/.wt-base")
    end
    if test -z "$target_branch"
        set target_branch (git -C $root_dir symbolic-ref refs/remotes/origin/HEAD 2>/dev/null | string replace 'refs/remotes/origin/' '')
    end
    if test -z "$target_branch"
        for cand in main master
            if git -C $root_dir rev-parse --verify $cand &>/dev/null
                set target_branch $cand
                break
            end
        end
    end
    if test -z "$target_branch"
        echo "🚫 could not determine target branch — create worktree with 'wt start' or set .wt-base manually" | __wt_tee >&2
        return 1
    end

    # Refuse if the main checkout's uncommitted changes overlap files this merge
    # touches — git would fail mid-way and leave root_dir half-merged. Unrelated
    # WIP in root_dir is the normal reason to use worktrees, so it's allowed.
    set -l root_dirty (git -C $root_dir diff --name-only HEAD 2>/dev/null)
    set -l merge_files (git -C $root_dir diff --name-only $target_branch...$task_branch 2>/dev/null)
    set -l clash
    for f in $root_dirty
        contains -- $f $merge_files; and set -a clash $f
    end
    if test -n "$clash"
        echo "🚫 $root_dir has uncommitted changes to files this merge touches — commit or stash them before running wt done:" | __wt_tee >&2
        printf '   %s\n' $clash | __wt_tee >&2
        return 1
    end
    if test -n "$root_dirty"
        echo "⚠️  destination $root_dir has uncommitted changes (not touched by this merge):" | __wt_tee
        printf '   %s\n' $root_dirty | __wt_tee
        read -l -P 'continue? [y/N] ' answer
        or return 1
        string match -qi y -- "$answer"; or return 1
    end

    # 2. Merge from primary repo ($root_dir). The integration branch is often checked out only
    #    there; a task worktree cannot check it out, which used to yield a false "Already up to date".
    echo "🔀 Merging into $target_branch" | __wt_tee
    git -C $root_dir fetch origin $target_branch 2>/dev/null; or echo "  (no remote / fetch skipped)" | __wt_tee
    git -C $root_dir checkout $target_branch 2>&1 | __wt_tee
    if test $pipestatus[1] -ne 0
        echo "🚫 could not checkout $target_branch in $root_dir (resolve repo state and retry)" | __wt_tee >&2
        return 1
    end
    # Re-run after a conflicted merge: handle the leftover state instead of blindly re-merging.
    # A bare `git merge` cannot resume a conflicted merge, so the old "just run wt done again"
    # advice looped on the same error until the user committed.
    if git -C $root_dir rev-parse -q --verify MERGE_HEAD &>/dev/null
        echo "🚫 unfinished merge in $root_dir — resolve the conflicts, then:" | __wt_tee >&2
        echo "     git add -u && git commit --no-edit" | __wt_tee >&2
        echo "   then re-run: wt done $name" | __wt_tee >&2
        return 2
    end
    if git -C $root_dir merge-base --is-ancestor $task_branch $target_branch &>/dev/null
        echo "  $task_branch already merged into $target_branch — skipping to cleanup" | __wt_tee
    else
        # Fast-forward only. `git pull` honours pull.rebase=true, which rewrites a
        # merge-heavy local integration branch into new SHAs and then replays
        # every worktree's old commits as conflicts on the next run.
        git -C $root_dir merge --ff-only origin/$target_branch 2>/dev/null | __wt_tee
        test $pipestatus[1] -eq 0; or echo "  (no remote or $target_branch ahead of origin — ff skipped)" | __wt_tee
        git -C $root_dir merge $task_branch --no-edit --no-verify 2>&1 | __wt_tee
        if test $pipestatus[1] -ne 0
            echo "🚫 conflicts merging $task_branch into $target_branch. Finish in $root_dir:" | __wt_tee >&2
            echo "     1. resolve the conflicted files" | __wt_tee >&2
            echo "     2. git add -u && git commit --no-edit" | __wt_tee >&2
            echo "     3. wt done $name   (completes cleanup)" | __wt_tee >&2
            return 2
        end
        echo "  merged $task_branch -> $target_branch (local only — push manually if needed)" | __wt_tee
    end

    # 3. Safety gate — refuse to touch the worktree or branch unless task_branch is
    #    provably merged into target_branch. Last line of defense against deleting
    #    unmerged work; do not remove or relax this check.
    if not git -C $root_dir merge-base --is-ancestor $task_branch $target_branch &>/dev/null
        echo "🚫 $task_branch is NOT fully merged into $target_branch — refusing to remove worktree or branch." | __wt_tee >&2
        echo "   worktree kept: $wtdir" | __wt_tee >&2
        echo "   branch kept:   $task_branch" | __wt_tee >&2
        echo "   Resolve manually (merge/rebase/push), then re-run: wt done $name" | __wt_tee >&2
        return 1
    end

    # 4. Cleanup — remove worktree first so task_branch is no longer checked out, then delete branch ref
    echo "💀 Removing worktree" | __wt_tee
    git -C $root_dir worktree remove $wtdir 2>/dev/null
    or git -C $root_dir worktree remove --force $wtdir 2>/dev/null
    git -C $root_dir worktree prune
    git -C $root_dir branch -d $task_branch 2>/dev/null | __wt_tee
    if test $pipestatus[1] -ne 0
        echo "🚫 could not delete $task_branch even though it's merged into $target_branch (unexpected — left intact for manual cleanup)" | __wt_tee >&2
        return 1
    end

    echo "" | __wt_tee
    echo "🏆 Done: $name -- merged to $target_branch" | __wt_tee
end

# ── wt done (no args, not under worktree: fzf single-select) ────────
function __wt_done_interactive -a root_dir worktree_dir
    if not type -q fzf
        echo "🚫 wt done with no task name (outside a task worktree) requires fzf (install: https://github.com/junegunn/fzf)" >&2
        return 1
    end

    set -l names
    for entry in $worktree_dir/*/
        test -d "$entry"; or continue
        set -l n (basename $entry)
        test -n "$n"; or continue
        set names $names $n
    end
    if test (count $names) -eq 0
        echo "🚫 no task worktrees under $worktree_dir" >&2
        return 1
    end

    set -l picked (printf '%s\n' $names | sort | fzf \
        --header='Task to finish — pick one (enter confirms, esc cancels):' \
        --prompt='done> ')
    if test $status -ne 0
        return 1
    end
    test -n "$picked"; or return 1
    __wt_done $root_dir $worktree_dir $picked
end

# ── wt kill (no args, fzf multi-select) ───────────────────────────────
function __wt_kill_interactive -a root_dir worktree_dir
    if not type -q fzf
        echo "🚫 wt kill with no task name requires fzf (install: https://github.com/junegunn/fzf)" >&2
        return 1
    end

    set -l names
    for entry in $worktree_dir/*/
        test -d "$entry"; or continue
        set -l n (basename $entry)
        test -n "$n"; or continue
        set names $names $n
    end
    if test (count $names) -eq 0
        echo "🚫 no task worktrees under $worktree_dir" >&2
        return 1
    end

    set -l picked (printf '%s\n' $names | sort | fzf --multi \
        --header='Tasks to abandon — tab toggles selection, enter confirms (esc cancels):' \
        --prompt='kill> ')
    if test $status -ne 0
        return 1
    end
    for n in $picked
        test -n "$n"; or continue
        __wt_kill $root_dir $worktree_dir $n
    end
end

# ── wt kill <name> ────────────────────────────────────────────────────
function __wt_kill -a root_dir worktree_dir name
    set -l wtdir "$worktree_dir/$name"

    if test -z "$name"
        echo "usage: wt kill [name]  (no name: multi-select via fzf if installed)" >&2
        return 1
    end
    if not test -d "$wtdir"
        echo "🚫 worktree '$name' not found at $wtdir" >&2
        return 1
    end

    cd $root_dir
    or begin
        echo "🚫 could not cd to project root $root_dir" >&2
        return 1
    end

    echo "🪓 Abandoning task: $name"
    git -C $root_dir worktree remove $wtdir 2>/dev/null
    or begin
        git -C $root_dir worktree remove --force $wtdir 2>/dev/null; or true
        rm -rf $wtdir
    end
    git -C $root_dir worktree prune
    git -C $root_dir branch -D "task/$name" 2>/dev/null; or true
    echo "💀 Abandoned: $name"
end

# ── wt open (no args, tv or fzf single-select) ───────────────────────
function __wt_open_interactive -a root_dir worktree_dir
    if command -q tv
        tv --height 20 git-worktrees $root_dir
        return
    end

    if not type -q fzf
        echo "🚫 wt open with no task name (outside a task worktree) requires tv or fzf" >&2
        return 1
    end

    set -l names
    for entry in $worktree_dir/*/
        test -d "$entry"; or continue
        set -l n (basename $entry)
        test -n "$n"; or continue
        set names $names $n
    end
    if test (count $names) -eq 0
        echo "🚫 no task worktrees under $worktree_dir" >&2
        return 1
    end

    set -l picked (printf '%s\n' $names | sort | fzf \
        --header='Task to open — pick one (enter confirms, esc cancels):' \
        --prompt='open> ')
    if test $status -ne 0
        return 1
    end
    test -n "$picked"; or return 1
    __wt_open $root_dir $worktree_dir $picked
end

# ── wt open <name> ────────────────────────────────────────────────────
function __wt_open -a root_dir worktree_dir name
    set -l wtdir "$worktree_dir/$name"

    if test -z "$name"
        echo "usage: wt open [name]  (name defaults when cwd is under .worktrees/<name>)" >&2
        return 1
    end
    if not test -d "$wtdir"
        echo "🚫 worktree '$name' not found at $wtdir" >&2
        return 1
    end

    cd $wtdir
    echo "🌳 Now in worktree: $name"
end

# ── wt nuke (interactive) ─────────────────────────────────────────────
function __wt_clean -a root_dir worktree_dir
    echo "WARNING: This will remove ALL worktrees in $worktree_dir/"
    echo "Unmerged changes will be lost."
    echo ""
    git -C $root_dir worktree list --verbose
    echo ""
    read -p 'echo "Type yes to proceed: "' confirm
    test "$confirm" = yes; or begin
        echo "Aborted."
        return 1
    end

    for wt in $worktree_dir/*/
        test -d "$wt"; or continue
        set -l name (basename $wt)
        echo "Removing $name..."
        git -C $root_dir worktree remove $wt 2>/dev/null
        or begin
            git -C $root_dir worktree remove --force $wt 2>/dev/null; or true
            rm -rf $wt
        end
    end

    echo "🏆 All worktrees removed"
end
