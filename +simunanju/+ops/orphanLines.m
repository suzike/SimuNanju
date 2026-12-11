function h = orphanLines(sys)
%ORPHANLINES Handles of line segments with no source or no destination.
%   Programmatic block deletion does not heal a branched net the way the
%   editor does, so an edit can leave unreachable segments behind. Callers
%   capture this list before their edit and pass it to removeOrphanLines as
%   `keep`, so only orphans created by the edit are removed.
h = zeros(0,1);
ls = find_system(sys,'FindAll','on','Type','line');
for k = 1:numel(ls)
    l = ls(k);
    if ~ishandle(l), continue; end
    s = get_param(l,'SrcPortHandle');
    d = get_param(l,'DstPortHandle');
    if isempty(s) || any(s <= 0) || isempty(d) || any(d <= 0)
        h(end+1,1) = l; %#ok<AGROW>
    end
end
end
