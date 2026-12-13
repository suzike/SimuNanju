function evidence = bench_layout_quality(outDir, subset)
%BENCH_LAYOUT_QUALITY Measure the layout engine against the ORIGINAL human layout.
%   Unlike test_general_models (which only asserts "better than a random
%   scatter"), this harness records three columns per model:
%     human   - metrics of the pristine shipped diagram (MathWorks hand layout)
%     scatter - metrics after a deterministic scramble
%     after   - metrics of the published engine output
%   The headline number is the gap to human, not the gain over scatter.
%   Nothing here asserts; it reports. Use it to compare engine revisions.
%
%   bench_layout_quality(outDir)          - full set
%   bench_layout_quality(outDir, 'rpt')   - Report Generator demos only
%   bench_layout_quality(outDir, 'hdl')   - HDL / dataflow demos only

arguments
    outDir (1,1) string = string(fullfile(tempdir,'SimuNanjuBench'))
    subset (1,1) string = "all"
end
if ~isfolder(outDir), [ok,msg]=mkdir(outDir); assert(ok,'%s',msg); end

cases = modelCatalog(subset);
evidence = struct('model',{},'group',{},'blocks',{},'human',{},'scatter',{},'after',{}, ...
    'strategy',{},'elapsed',{},'gap',{},'status',{},'note',{});

for c = 1:size(cases,1)
    name = cases{c,1}; grp = cases{c,2}; src = cases{c,3};
    if ~isfile(src)
        fprintf('SKIP %-46s (not installed)\n', name);
        evidence(end+1) = emptyRow(name,grp,'skip','not installed'); %#ok<AGROW>
        continue
    end
    folder = tempname(char(outDir)); mkdir(folder);
    cleanup = onCleanup(@() rmdirQuiet(folder));
    [~,base,ext] = fileparts(name);
    [~,token] = fileparts(folder);
    dst = fullfile(folder,['snj_bench_' token(end-10:end) '_' regexprep(base,'[^A-Za-z0-9]','') ext]);
    copyfile(src,dst); fileattrib(dst,'+w');
    % Data dictionaries are referenced by bare file name, so every .sldd in
    % the model's own folder has to travel with the copy. Missing them reads as
    % "dictionary not readable", which looks like a tool failure but is not.
    dds = dir(fullfile(fileparts(src),'*.sldd'));
    for k = 1:numel(dds)
        copyfile(fullfile(dds(k).folder,dds(k).name), folder);
    end
    % Model callbacks may need the demo folder on the path.
    addpath(fileparts(src));
    try
        h = load_system(dst); sourceGuard = onCleanup(@()close_system(h,0));
        model = get_param(h,'Name');
        human = simunanju.metrics.layoutMetrics(model);
        if human.numBlocks < 3
            clear sourceGuard
            fprintf('SKIP %-46s (%d blocks)\n', name, human.numBlocks);
            evidence(end+1) = emptyRow(name,grp,'skip','fewer than 3 blocks'); %#ok<AGROW>
            continue
        end
        % A very large layer would dominate the run; record it as too-large
        % rather than silently spending half an hour on one model.
        if human.numBlocks > 800
            clear sourceGuard
            fprintf('SKIP %-46s (%d blocks, above the 800-block budget) ', name, human.numBlocks);
            evidence(end+1) = emptyRow(name,grp,'too-large', sprintf('%d blocks', human.numBlocks));
            continue
        end
        rng(7); blocks = find_system(model,'SearchDepth',1,'Type','Block');
        for k = 1:numel(blocks)
            p = get_param(blocks{k},'Position'); w = p(3)-p(1); ht = p(4)-p(2);
            x = 20+round(rand*900); y = 20+round(rand*700);
            set_param(blocks{k},'Position',[x y x+w y+ht]);
        end
        save_system(h,'SaveDirtyReferencedModels','off'); clear sourceGuard
        h = load_system(dst); sourceGuard = onCleanup(@()close_system(h,0));
        model = get_param(h,'Name');
        scatter = simunanju.metrics.layoutMetrics(model);
        [signature,inputGeometry] = simunanju.layout.diagramSignature(model);
        bytes = readBytes(dst);
        tic
        r = simunanju.previewLayout(model,'OutputDir',folder,'OpenPreview',false, ...
            'Mode','auto','ForceReevaluate',true);
        secs = toc;
        if ~r.accepted
            clear sourceGuard
            fprintf('FAIL %-46s no admissible layout: %s\n', name, r.reason);
            row = emptyRow(name,grp,'no-output',r.reason);
            row.human = human; row.scatter = scatter; row.blocks = human.numBlocks;
            evidence(end+1) = row; %#ok<AGROW>
            continue
        end
        assert(isequal(bytes,readBytes(dst)),'%s: source modified.',name);
        preview = load_system(r.file); previewGuard = onCleanup(@()close_system(preview,0));
        assert(isequaln(signature,simunanju.layout.diagramSignature(r.previewScope)), ...
            '%s: semantics changed.',name);
        [~,goalGeometry]=simunanju.layout.diagramSignature(r.previewScope);
        clear previewGuard
        % Score the result a menu user gets, not the scratch diagram. A
        % branch can be re-routed during writeback even if both ends match.
        ctx=simunanju.Context(model); st=ctx.undoStack(); depth=st.depth();
        applied=simunanju.applyLayoutInPlace(r,ctx);
        [s1,g1]=simunanju.layout.diagramSignature(model);
        assert(isequaln(s1,signature)&&isequaln(g1,goalGeometry), ...
            '%s: live writeback differs from the verified preview.',name);
        a=simunanju.metrics.layoutMetrics(model);
        assert(applied.undo && st.depth()==depth+1,'%s: expected one layout undo.',name);
        st.undo(); [su,gu]=simunanju.layout.diagramSignature(model);
        assert(isequaln(su,signature)&&isequaln(gu,inputGeometry)&&isequal(bytes,readBytes(dst)), ...
            '%s: undo or the on-disk input did not match the baseline.',name);
        clear sourceGuard
        gap = gapToHuman(human,a);
        fprintf('%-46s %4db  cross %5d|%5d|%5d  thru %3d|%3d|%3d  bend %5d|%5d|%5d  split %2d|%2d|%2d  gap %4d|%4d  aspect %4.1f|%4.1f  %5.1fs  %s\n', ...
            name, a.numBlocks, human.numCrossings, scatter.numCrossings, a.numCrossings, ...
            human.numLinesCrossingBlocks, scatter.numLinesCrossingBlocks, a.numLinesCrossingBlocks, ...
            human.numBends, scatter.numBends, a.numBends, ...
            human.numFarSplitPoints, scatter.numFarSplitPoints, a.numFarSplitPoints, ...
            human.maxVerticalGap, a.maxVerticalGap, human.aspectRatio, a.aspectRatio, secs, r.strategy);
        evidence(end+1) = struct('model',name,'group',grp,'blocks',a.numBlocks, ...
            'human',human,'scatter',scatter,'after',a,'strategy',r.strategy, ...
            'elapsed',secs,'gap',gap,'status','ok','note',''); %#ok<AGROW>
    catch ME
        clear previewGuard sourceGuard
        fprintf('ERROR %-44s %s\n', name, ME.message);
        row = emptyRow(name,grp,'error',ME.message);
        evidence(end+1) = row; %#ok<AGROW>
    end
    delete(cleanup);
end

f = fopen(fullfile(outDir,'bench_layout_quality.json'),'wt','n','UTF-8'); assert(f>=0);
fc = onCleanup(@() fclose(f));
fprintf(f,'%s\n',jsonencode(evidence,'PrettyPrint',true));
delete(fc);
printSummary(evidence);
end

function rows = modelCatalog(subset)
mr = matlabroot;
rpt = fullfile(mr,'toolbox','rptgenext','rptgenextdemos');
rptNames = { 'slrgex_f14.slx'; 'slrgex_sf_climate_control.slx'; 'slrgex_fuelsys.slx'; ...
    'slrgex_stt_boiler.slx'; 'slrgex_sf_car.slx'; 'slrgex_vdp.slx'; ...
    'slrgex_slexLawOfLargeNumbersExample.slx'; 'slrgex_annotation.slx'; ...
    'slrgex_ccaller.slx'; 'slrgex_cfunction.slx'; 'slrgex_radar_eml.slx'; ...
    'slrgex_sltestTestSequenceDebouncerExample.slx'; 'slrgex_fuelsys_fuel_rate_control.slx' };
rows = cell(0,3);
if any(strcmp(subset,["all","rpt"]))
    for k=1:numel(rptNames)
        rows(end+1,:) = {rptNames{k},'rpt',fullfile(rpt,rptNames{k})}; %#ok<AGROW>
    end
end
if any(strcmp(subset,["all","hdl"]))
    hdlNames = { 'soc_histogram_equalization_frame.slx'; 'soc_image_rotation.slx'; ...
        'soc_motor_behavior.slx'; 'soc_task_execution.slx'; 'whdlOFDMRx.slx'; ...
        'nrhdlSSBDetection.slx'; 'ltehdlCellSearch.slx'; 'dvbs2hdlReceiver.slx' };
    for k=1:numel(hdlNames)
        hit = dir(fullfile(mr,'toolbox','**',hdlNames{k}));
        if ~isempty(hit)
            rows(end+1,:) = {hdlNames{k},'hdl',fullfile(hit(1).folder,hit(1).name)}; %#ok<AGROW>
        end
    end
end
if any(strcmp(subset,["all","holdout"]))
    % Held-out models: large dataflow / hardware designs that share nothing with
    % the seven control-system demos. They exist to show whether the engine
    % generalises or only works on the fixture family it was tuned against.
    holdout = { 'soc_histogram_equalization_frame.slx'; 'soc_image_rotation.slx'; ...
        'soc_motor_behavior.slx'; 'whdlOFDMRx.slx'; 'whdlOFDMTx.slx'; ...
        'nrhdlSSBDetection.slx'; 'ltehdlCellSearch.slx'; 'dvbs2hdlReceiver.slx' };
    for k=1:numel(holdout)
        hit = dir(fullfile(mr,'toolbox','**',holdout{k}));
        if ~isempty(hit)
            rows(end+1,:) = {holdout{k},'holdout',fullfile(hit(1).folder,hit(1).name)}; %#ok<AGROW>
        end
    end
end
end

function g = gapToHuman(human,after)
% Positive = worse than the human layout. Ratios are guarded against 0.
f = {'numBlockOverlaps','numLinesCrossingBlocks','numNonOrthogonalSegments', ...
     'numCrossings','numBends'};
g = struct();
for k=1:numel(f)
    n = f{k};
    g.(n) = after.(n) - human.(n);
    g.([n 'Ratio']) = after.(n) / max(1,human.(n));
end
g.aspectRatio = after.aspectRatio - human.aspectRatio;
g.areaRatio = after.layoutArea / max(1,human.layoutArea);
g.lengthRatio = after.totalLineLength / max(1,human.totalLineLength);
% Composite defect cost, same weights the gate documents.
hc = 8*human.numCrossings + 10*human.numLinesCrossingBlocks + ...
     3*human.numNonOrthogonalSegments + human.numBends + 20*human.numBlockOverlaps;
ac = 8*after.numCrossings + 10*after.numLinesCrossingBlocks + ...
     3*after.numNonOrthogonalSegments + after.numBends + 20*after.numBlockOverlaps;
g.defectCostHuman = hc; g.defectCostAfter = ac;
g.defectCostRatio = ac / max(1,hc);
end

function printSummary(ev)
ok = ev(strcmp({ev.status},'ok'));
fprintf('\n=== SUMMARY (%d measured, %d skipped/failed) ===\n', numel(ok), numel(ev)-numel(ok));
if isempty(ok), return; end
fprintf('%-46s %8s %8s %8s %8s\n','model','crossR','thruR','bendR','defectR');
for k=1:numel(ok)
    g = ok(k).gap;
    fprintf('%-46s %8.2f %8.2f %8.2f %8.2f\n', ok(k).model, ...
        g.numCrossingsRatio, g.numLinesCrossingBlocksRatio, g.numBendsRatio, g.defectCostRatio);
end
fprintf('median defect-cost ratio vs human: %.2f\n', median(arrayfun(@(e) e.gap.defectCostRatio, ok)));
fprintf('models at or better than human on crossings: %d/%d\n', ...
    nnz(arrayfun(@(e) e.gap.numCrossings, ok)<=0), numel(ok));
fprintf('models with zero through-block: %d/%d\n', ...
    nnz(arrayfun(@(e) e.after.numLinesCrossingBlocks==0, ok)), numel(ok));
fprintf('models with zero overlaps: %d/%d\n', ...
    nnz(arrayfun(@(e) e.after.numBlockOverlaps==0, ok)), numel(ok));
fprintf('models with zero far split points: %d/%d\n', ...
    nnz(arrayfun(@(e) e.after.numFarSplitPoints==0, ok)), numel(ok));
fprintf('median vertical gap human|after: %.0f|%.0f px\n', ...
    median(arrayfun(@(e) e.human.maxVerticalGap, ok)), ...
    median(arrayfun(@(e) e.after.maxVerticalGap, ok)));
% Supplementary readability metrics. A violation is a
% readability lead, not a gate failure; the counts make progress visible.
inv = {'numAntiClockwiseEdges','numBulges','numTopPortClaws', ...
    'numEastWestPortsOffGrid','numSplitPointsBeyond80','numStackingStacks', ...
    'numSelfCrossingFeedbackLoops'};
fprintf('Readability issues human|after:');
for k = 1:numel(inv)
    fprintf(' %s %d|%d', inv{k}, ...
        nnz(arrayfun(@(e) fieldOr(e.human,inv{k})>0, ok)), ...
        nnz(arrayfun(@(e) fieldOr(e.after,inv{k})>0, ok)));
end
fprintf('\n');
fprintf('too-close line length median human|after: %.0f|%.0f px\n', ...
    median(arrayfun(@(e) fieldOr(e.human,'totalTooSmallLineLineDistance'), ok)), ...
    median(arrayfun(@(e) fieldOr(e.after,'totalTooSmallLineLineDistance'), ok)));
end

function v = fieldOr(s,name)
v = 0; if isstruct(s) && isfield(s,name) && isnumeric(s.(name)) && isscalar(s.(name)), v = s.(name); end
end

function row = emptyRow(name,grp,status,note)
row = struct('model',name,'group',grp,'blocks',0,'human',[],'scatter',[],'after',[], ...
    'strategy','','elapsed',0,'gap',[],'status',status,'note',note);
end

function bytes = readBytes(file)
f = fopen(file,'rb'); assert(f>=0); c = onCleanup(@() fclose(f));
bytes = fread(f,inf,'*uint8');
end

function rmdirQuiet(folder)
if isfolder(folder)
    [~] = rmdir(folder,'s');
end
end
