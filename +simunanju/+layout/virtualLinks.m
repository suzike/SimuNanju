function V = virtualLinks(G)
%VIRTUALLINKS Read-only logical relations for one buildGraph scope, without compiling.
%   tags: [Goto From]. bus: [producer consumer outputPort inputPort].
%   busPaths(k) names the flat element in bus(k,:). Indices refer to G.blocks;
%   these hints are not additional physical wires.
V.tags = zeros(0,2);
V.bus = zeros(0,4);
V.busPaths = strings(0,1);
blocks = G.blocks(:);
if isempty(blocks), return; end
try
    scope = getfullname(G.system);
catch
    return  % The scope is no longer loaded.
end
kind = readText(blocks,'BlockType');
kind(readText(blocks,'Parent') ~= string(scope)) = "";

send = find(kind == "Goto");
recv = find(kind == "From");
if ~isempty(send) && ~isempty(recv)
    % Count every sender before filtering visibility: a second Goto of any
    % visibility with this spelling makes the local proof ambiguous.
    names = readText(blocks(send),'GotoTag');
    keep = uniqueNames(names) & readText(blocks(send),'TagVisibility') == "local";
    send = send(keep);
    [ok,at] = ismember(readText(blocks(recv),'GotoTag'),names(keep));
    if any(ok), V.tags = [send(at(ok),1) recv(ok,1)]; end
end

% Only a direct physical Creator/1 -> Selector/1 joins the two name spaces.
e = G.edges;
if isempty(e), return; end
src = kind(e(:,1)); dst = kind(e(:,2));
links = e(src == "BusCreator" & dst == "BusSelector" & e(:,3) == 1 & e(:,4) == 1,1:2);
if isempty(links), return; end
endpoint = ~ismember(kind,["", "BusCreator", "BusSelector", "BusAssignment"]);
inputs = e(dst == "BusCreator" & endpoint(e(:,1)),:);
outputs = e(src == "BusSelector" & endpoint(e(:,2)),:);
for creator = unique(links(:,1)).'
    produced = elementNames(blocks{creator},true);
    in = inputs(inputs(:,2) == creator & inputs(:,4) <= numel(produced),:);
    if isempty(in), continue; end
    names = produced(in(:,4));
    for selector = links(links(:,1) == creator,2).'
        selected = elementNames(blocks{selector},false);
        out = outputs(outputs(:,1) == selector & outputs(:,3) <= numel(selected),:);
        if isempty(out), continue; end
        % Index before matching: a skipped selection must not shift later pins.
        paths = selected(out(:,3));
        [hit,at] = ismember(paths,names);
        hit = hit & paths ~= "";
        if ~any(hit), continue; end
        producers = in(at(hit),:);
        V.bus = [V.bus; producers(:,1) out(hit,2) producers(:,3) out(hit,4)]; %#ok<AGROW>
        V.busPaths = [V.busPaths; paths(hit)]; %#ok<AGROW>
    end
end
end

function names = elementNames(block,isCreator)
% Keep one slot per physical port. An unreadable block invalidates only its bus.
names = strings(0,1);
try
    ph = get_param(block,'PortHandles');
    if isCreator
        % Explicit bus types or port-name lists can override wire labels.
        if ~strcmp(get_param(block,'OutDataTypeStr'),'Inherit: auto') || ...
                str2double(get_param(block,'Inputs')) ~= numel(ph.Inport), return; end
        % Count boundary and nested inputs too, even though they are not
        % eligible producers. Never synthesize a name for an unnamed input.
        labels = strings(numel(ph.Inport),1);
        for k = 1:numel(ph.Inport)
            line = get_param(ph.Inport(k),'Line');
            if line <= 0, continue; end
            parent = get_param(line,'LineParent');
            while parent > 0
                line = parent; parent = get_param(line,'LineParent');
            end
            labels(k) = string(get_param(line,'Name'));
        end
    else
        if ~strcmp(get_param(block,'OutputAsBus'),'off'), return; end
        labels = strtrim(split(string(get_param(block,'OutputSignals')),","));
        if numel(labels) ~= numel(ph.Outport), return; end
    end
catch
    return
end
if isempty(labels), return; end
% Only plain, unique element names; never match a suffix of a dotted path.
names = labels(:);
names(~uniqueNames(names) | ~cellfun(@isvarname,cellstr(names))) = "";
end

function ok = uniqueNames(names)
[~,~,group] = unique(names);
count = accumarray(group,1);
ok = count(group) == 1 & strlength(strtrim(names)) > 0;
end

function values = readText(blocks,key)
% Keep the normal path batched; one stale path should not hide other links.
try
    values = string(get_param(blocks,key));
    values = values(:);
catch
    values = strings(numel(blocks),1);
    for k = 1:numel(blocks)
        try
            values(k) = string(get_param(blocks{k},key));
        catch
            continue
        end
    end
end
end
