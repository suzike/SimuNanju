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
    [f,cw] = diagnosticCopy(src,false); work=fileparts(f);
    h = load_system(f); owner=onCleanup(@()close_system(h,0)); name = get_param(h,'Name');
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
    clear owner cw
end
end
