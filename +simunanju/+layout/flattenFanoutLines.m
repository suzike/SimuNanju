function n = flattenFanoutLines(scope)
%FLATTENFANOUTLINES Rebuild only multi-branch fanout trees as flat branches.
% Source port, destination ports and root signal metadata are preserved.
% This is a graphical line-tree regrouping; connectivity is unchanged.
roots = get_param(scope,'Lines');
if isempty(roots), n = 0; return; end
roots = reshape([roots.Handle],[],1);
tripleBudget = 0;
allLines = find_system(scope,'SearchDepth',1,'FindAll','on','LookUnderMasks','all', ...
    'FollowLinks','off','Type','line');
for q = 1:numel(allLines)
    chq = get_param(allLines(q),'LineChildren'); chq = chq(chq > 0);
    if numel(chq) >= 3, tripleBudget = tripleBudget + 1; end
end
n = 0;
for r = reshape(roots,1,[])
    ch = get_param(r,'LineChildren'); ch = ch(ch > 0);
    if isempty(ch), continue; end
    src = get_param(r,'SrcPortHandle');
    if src <= 0, continue; end
    meta = struct('Name',get_param(r,'Name'),'Tag',get_param(r,'Tag'), ...
        'Description',get_param(r,'Description'));
    hasChildMeta = false;
    for q = reshape(ch,1,[])
        if ~strcmp(get_param(q,'Name'),meta.Name) || ...
                ~strcmp(get_param(q,'Tag'),meta.Tag) || ...
                ~strcmp(get_param(q,'Description'),meta.Description)
            hasChildMeta = true; break;
        end
    end
    if hasChildMeta, continue; end
    leaves = traverse(r);
    dst = zeros(0,1);
    for h = reshape(leaves,1,[])
        p = get_param(h,'DstPortHandle');
        p = p(p > 0);
        dst = [dst; p(:)]; %#ok<AGROW>
    end
    dst = unique(dst,'stable');
    if numel(dst) < 2, continue; end
    if numel(dst) > 2
        if tripleBudget <= 0, continue; end
        tripleBudget = tripleBudget - 1;
    end
    delete_line(r);
    for p = reshape(dst,1,[])
        add_line(scope,src,p,'autorouting','on');
    end
    nr = get_param(src,'Line');
    if nr > 0
        if ~isempty(meta.Name), set_param(nr,'Name',meta.Name); end
        if ~isempty(meta.Tag), set_param(nr,'Tag',meta.Tag); end
        if ~isempty(meta.Description), set_param(nr,'Description',meta.Description); end
    end
    n = n + 1;
end
end

function acc = traverse(root)
acc = root;
stack = root;
while ~isempty(stack)
    h = stack(1); stack(1) = [];
    ch = get_param(h,'LineChildren'); ch = ch(ch > 0);
    if ~isempty(ch)
        acc = [acc; ch(:)]; %#ok<AGROW>
        stack = [stack; ch(:)]; %#ok<AGROW>
    end
end
end
