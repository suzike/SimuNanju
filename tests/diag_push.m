function diag_push(models)
%DIAG_PUSH One pass: where the time goes (per strategy, per sweep) and whether
%the graph matches the drawn wires, on the held-out models.
arguments
    models (1,:) string = ["soc_image_rotation","nrhdlSSBDetection"]
end
for i = 1:numel(models)
    m = char(models(i));
    src = which([m '.slx']);
    if isempty(src), fprintf('%-24s not found\n', m); continue; end
    demos = fileparts(src); addpath(demos);
    work = tempname; mkdir(work); cw = onCleanup(@() rmdir(work,'s')); %#ok<NSAGU>
    f = fullfile(work,'p.slx'); copyfile(src,f); fileattrib(f,'+w');
    dds = dir(fullfile(demos,'*.sldd'));
    for k = 1:numel(dds), copyfile(fullfile(dds(k).folder,dds(k).name), work); end
    h = load_system(f); name = get_param(h,'Name');
    fprintf('\n=== %s ===\n', m);

    % ---- graph fidelity ----
    g = simunanju.layout.buildGraph(name);
    ls = find_system(name,'SearchDepth',1,'FindAll','on','Type','line');
    types = string(get_param(find_system(name,'SearchDepth',1,'Type','block'),'BlockType'));
    virt = ["BusCreator","BusSelector","From","Goto","SignalConversion","Mux","Demux"];
    fprintf('blocks %d core %d graphEdges %d lines %d virtual %d\n', numel(types), ...
        numel(g.blocks), size(g.edges,1), numel(ls), nnz(ismember(types,virt)));
    fed = 0; tot = 0;
    for k = 1:numel(g.blocks)
        ph = get_param(g.blocks{k},'PortHandles');
        for p = reshape(ph.Inport,1,[])
            if p == -1, continue; end
            tot = tot + 1;
            l = get_param(p,'Line');
            if l <= 0, continue; end
            while get_param(l,'LineParent') ~= -1, l = get_param(l,'LineParent'); end
            sp = get_param(l,'SrcPortHandle');
            if isempty(sp) || sp <= 0, continue; end
            if any(strcmp(get_param(get_param(sp,'Parent'),'BlockType'), virt))
                fed = fed + 1;
            end
        end
    end
    fprintf('core inputs fed by a VIRTUAL block: %d of %d\n', fed, tot);

    % ---- timing by strategy ----
    t0 = tic;
    r = simunanju.previewLayout(name,'OutputDir',work,'ForceReevaluate',true,'OpenPreview',false);
    total = toc(t0);
    fprintf('total %.1fs  accepted=%d  strategy=%s  sweeps=%d\n', total, r.accepted, ...
        r.strategy, numel(r.stability.history));
    secs = [r.trials.seconds];
    if ~isempty(secs)
        [~,ord] = sort(secs,'descend');
        for j = 1:min(4,numel(ord))
            t = r.trials(ord(j));
            fprintf('   %-24s %7.1fs  %s\n', t.strategy, t.seconds, t.reason);
        end
    end
    bdclose('all'); delete(cw);
end
end
