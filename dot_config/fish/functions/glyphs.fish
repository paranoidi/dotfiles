function glyphs --description '🎉 Print terminal-friendly glyphs and search them with fzf'
    for tool in curl jq fzf
        if not type -q $tool
            echo "🚫 $tool is not installed" >&2
            return 1
        end
    end
    set -l cache ~/.cache/glyphnames.json
    if not test -f $cache; or test -n "$(find $cache -mtime +30)"
        curl -fso $cache.tmp "https://raw.githubusercontent.com/ryanoasis/nerd-fonts/master/glyphnames.json"
        and mv $cache.tmp $cache
    end
    set -l out (mktemp /tmp/glyphs.XXXXXX)
    jq -r '
        to_entries[]
        | select(.value.char != null)
        | "\(.key)\t\(.value.char)"
    ' $cache | tail +2 | while read -l line
        set -l parts (string split \t -- $line)
        set -l cp (printf '%04x' "'$parts[2]")
        echo "$parts[1] $parts[2] \\u$cp"
    end | fzf --no-mouse --multi >$out
    if not test -s $out
        rm -f $out
        return 0
    end
    cat $out
    _clipboard_copy <$out
    and echo "🏆 copied "(count (cat $out))" glyph(s) to clipboard, saved in $out"
end
