function _snapshot_home --description 'Snapshot home directory via tsp if available'
    if not type -q home-snapshot
        return
    end

    if type -q tsp
        tsp home-snapshot >/dev/null
    else
        home-snapshot
    end
end
