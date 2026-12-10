function diag_graph(model)
%DIAG_GRAPH Compare the graph the engine sees with the wires actually drawn.
% A virtual block (Bus Creator/Selector, From/Goto, Signal Conversion) carries
% a signal without a direct block-to-block line, so a graph built only from
% PortConnectivity under-counts edges and mislays the whole diagram.
arguments
    model (1,1) string = "soc_image_rotation"
end
demos = fileparts(which(model + ".slx"));
if isempty(demos), error('model not found'); end
addpath(demos);
work = tempname; mkdir(work);
f = fullfile(work,'g.slx'); copyfile(fullfile(demos, model + ".slx"), f); fileattrib(f,'+w');
hit = dir(fullfile(demos,'*.sldd'));
for k = 1:numel(hit), copyfile(fullfile(hit(k).folder,hit(k).name), work); end
h = load_system(f); name = get_param(h,'Name');
bs = find_system(name,'SearchDepth',1,'Type','block');
types = string(get_param(bs,'BlockType'));
[ u,~,j ] = unique(types); cnt = accumarray(j,1);
fprintf('%s: %d blocks\n', model, numel(bs));
for k = 1:numel(u), fprintf('   %-20s %d\n', u(k), cnt(k)); end

g = simunanju.layout.buildGraph(name);
fprintf('graph: %d core blocks, %d edges\n', numel(g.blocks), size(g.edges,1));

% Wires actually present in the layer (root + children).
ls = find_system(name,'SearchDepth',1,'FindAll','on','Type','line');
fprintf('lines in the layer: %d\n', numel(ls));

% Virtual blocks that hide a connection from PortConnectivity.
virtual = ["BusCreator","BusSelector","From","Goto","SignalConversion","Mux","Demux","Selector"];
mask = ismember(types, virtual);
fprintf('virtual blocks: %d (%s)\n', nnz(mask), strjoin(cellstr(unique(types(mask))),', '));
if any(types=="BusSelector")
    sel = bs(types=="BusSelector");
    for k = 1:numel(sel)
        ph = get_param(sel{k},'PortHandles');
        nIn = sum(ph.Inport ~= -1); nOut = sum(ph.Outport ~= -1);
        fprintf('   BusSelector %-24s inputs %d outputs %d\n', get_param(sel{k},'Name'), nIn, nOut);
    end
end
% How many input ports are fed by a virtual block (invisible to buildGraph)?
fedByVirtual = 0; totalIn = 0;
for k = 1:numel(g.blocks)
    ph = get_param(g.blocks{k},'PortHandles');
    for p = reshape(ph.Inport,1,[])
        if p == -1, continue; end
        totalIn = totalIn + 1;
        l = get_param(p,'Line');
        if l <= 0, continue; end
        while get_param(l,'LineParent') ~= -1, l = get_param(l,'LineParent'); end
        sp = get_param(l,'SrcPortHandle');
        if isempty(sp) || sp <= 0, continue; end
        t = get_param(get_param(sp,'Parent'),'BlockType');
        if any(strcmp(t, virtual)), fedByVirtual = fedByVirtual + 1; end
    end
end
fprintf('core inputs fed by a virtual block: %d of %d\n', fedByVirtual, totalIn);
bdclose('all'); rmdir(work,'s');
end
