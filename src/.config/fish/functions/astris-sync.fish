# Sync the Astris (Switch emulator) data directory, ~/rom/switch/astris, between
# the two MacBooks, directly over SSH with rsync. Run it from either machine: it
# works out which side was used last and overwrites the stale side with it.
#
# "Used last" is the newest file modification time anywhere in the tree
# (.DS_Store aside): the emulator writes saves and metadata on every session,
# and rsync -a carries mtimes across, so two synced copies compare equal. This
# is newest-side-wins, not a merge: if both Macs were played on since the last
# sync, the older side's changes are replaced. Hence the preview and the prompt,
# and every file the sync overwrites is first moved to
# ~/rom/switch/.astris-sync-backups/<timestamp>/ on the receiving Mac. Files it
# deletes there are NOT backed up (macOS's openrsync skips deletions when
# --backup is on, so deletions run as a second pass without it); the preview
# lists them as "*deleting". Nothing prunes the backups directory.
#
# Only changed files travel, so a normal run moves a few save files rather than
# the 2 GB a zip round trip did.
#
# Needs SSH from the Mac it runs on to the other one: the peer's ssh alias
# below must resolve and the peer must have Remote Login on.
#
#   astris-sync            newest side wins; preview, then confirm
#   astris-sync -n         preview only
#   astris-sync -y         no confirmation prompt
#   astris-sync --push     force this Mac -> the other
#   astris-sync --pull     force the other Mac -> this one
function astris-sync -d "Sync ~/rom/switch/astris with the other MacBook (newest side wins)"
    argparse -x push,pull h/help n/dry-run y/yes push pull -- $argv
    or return

    if set -q _flag_help
        echo "usage: astris-sync [-n|--dry-run] [-y|--yes] [--push|--pull]"
        return 0
    end

    set -l rel rom/switch/astris
    set -l dir $HOME/$rel

    # the other MacBook, by ssh alias
    set -l me (scutil --get LocalHostName)
    set -l peer
    switch $me
        case Tims-MacBook-Air
            set peer macbook-m2max
        case Tims-MacBook-Pro
            set peer macbook-air
        case '*'
            echo "astris-sync: unknown host '$me': add it to the switch in astris-sync.fish" >&2
            return 1
    end

    if not test -d $dir
        echo "astris-sync: $dir does not exist on this Mac" >&2
        return 1
    end

    echo "astris-sync: checking $peer ..."
    if not ssh -o ConnectTimeout=10 $peer "test -d $rel"
        echo "astris-sync: cannot reach ~/$rel on '$peer' over ssh" >&2
        echo "  (needs a '$peer' Host entry in ~/.ssh/config and Remote Login on that Mac)" >&2
        return 1
    end

    # a running emulator holds saves open and would be synced mid-write
    if pgrep -iq 'astris|ryujinx'
        echo "astris-sync: the emulator is running on this Mac; quit it first" >&2
        return 1
    end
    if ssh $peer "pgrep -iq 'astris|ryujinx'"
        echo "astris-sync: the emulator is running on $peer; quit it first" >&2
        return 1
    end

    set -l direction
    if set -q _flag_push
        set direction push
    else if set -q _flag_pull
        set direction pull
    else
        set -l newest "-not -name .DS_Store -type f -exec stat -f %m '{}' + | sort -n | tail -1"
        set -l local_m (find $dir -not -name .DS_Store -type f -exec stat -f %m '{}' + | sort -n | tail -1)
        set -l peer_m (ssh $peer "find $rel $newest")
        if not string match -qr '^\d+$' -- "$local_m"; or not string match -qr '^\d+$' -- "$peer_m"
            echo "astris-sync: could not read the newest file time (this Mac: '$local_m', $peer: '$peer_m')" >&2
            return 1
        end
        echo "  this Mac ($me) last changed: "(date -r $local_m "+%Y-%m-%d %H:%M:%S")
        echo "  $peer last changed: "(date -r $peer_m "+%Y-%m-%d %H:%M:%S")
        if test $local_m -gt $peer_m
            set direction push
        else if test $peer_m -gt $local_m
            set direction pull
        else
            # same newest time: either in sync or changed in a way mtimes
            # don't show; a preview in one direction tells which
            set direction tie
        end
    end

    set -l src $dir/
    set -l dst $peer:$rel/
    set -l from "this Mac"
    set -l to $peer
    if test $direction = pull
        set src $peer:$rel/
        set dst $dir/
        set from $peer
        set to "this Mac"
    end

    set -l changes (rsync -a --delete --exclude .DS_Store --dry-run --itemize-changes $src $dst)
    or begin
        echo "astris-sync: rsync preview failed" >&2
        return 1
    end

    if test (count $changes) -eq 0
        echo "astris-sync: already in sync"
        return 0
    end

    if test $direction = tie
        echo "astris-sync: both sides have the same newest file time but differ in "(count $changes)" entries:" >&2
        printf '  %s\n' $changes[1..(math "min(20, "(count $changes)")")] >&2
        echo "  choose a direction with --push or --pull" >&2
        return 1
    end

    echo "astris-sync: $from -> $to, "(count $changes)" entries to change on $to:"
    printf '  %s\n' $changes[1..(math "min(40, "(count $changes)")")]
    if test (count $changes) -gt 40
        echo "  ... and "(math (count $changes)" - 40")" more"
    end

    if set -q _flag_dry_run
        return 0
    end

    if not set -q _flag_yes
        read -l -P "Overwrite ~/$rel on $to with the copy from $from? [y/N] " answer
        or return 1
        if not string match -qi y -- $answer
            echo "astris-sync: aborted, nothing changed"
            return 1
        end
    end

    set -l stamp (date +%Y%m%d-%H%M%S)
    set -l backup ../.astris-sync-backups/$stamp

    echo "astris-sync: copying (overwritten files go to ~/rom/switch/.astris-sync-backups/$stamp on $to) ..."
    rsync -a --exclude .DS_Store --backup --backup-dir=$backup $src $dst
    or begin
        echo "astris-sync: rsync copy failed; $to may be partly updated, re-run to finish" >&2
        return 1
    end

    # second pass: openrsync skips deletions while --backup is on
    rsync -a --delete --exclude .DS_Store $src $dst
    or begin
        echo "astris-sync: rsync delete pass failed; re-run to finish" >&2
        return 1
    end

    echo "astris-sync: done, $to now matches $from"
end
