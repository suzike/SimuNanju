function diag_pristine(models)
%DIAG_PRISTINE Does the tool damage a model that is ALREADY well laid out?
% The benchmark scrambles the human layout first, so "defect cost vs human"
% measures recovery, not damage. Real use starts from the user's own layout, and
% the only question that matters there is whether previewLayout accepts a
% change that makes it worse. This runs the tool on the untouched demo.
arguments
    models (1,:) string = ["soc_image_rotation","nrhdlSSBDetection","dvbs2hdlReceiver", ...
        "ltehdlCellSearch","whdlOFDMRx"]
end
for i = 1:numel(models)
    m = char(models(i));
    src = which([m '.slx']);
    if isempty(src), fprintf('%-28s not found\n', m); continue; end
    demos = fileparts(src);
    addpath(demos);
    work = tempname; mkdir(work); cw = onCleanup(@() rmdir(work,'s')); %#ok<NASGU>
    f = fullfile(work,'p.slx');
    copyfile(src, f); fileattrib(f,'+w');
    dds = dir(fullfile(demos,'*.sldd'));
    for k = 1:numel(dds), copyfile(fullfile(dds(k).folder,dds(k).name), work); end
    h = load_system(f); name = get_param(h,'Name');
    before = simunanju.metrics.layoutMetrics(name);
    fprintf('%-28s pristine cx%d th%d no%d bn%d ov%d\n', m, before.numCrossings, ...
        before.numLinesCrossingBlocks, before.numNonOrthogonalSegments, before.numBends, before.numBlockOverlaps);
    t = tic;
    try
        r = simunanju.previewLayout(name,'OutputDir',work,'ForceReevaluate',true,'OpenPreview',false);
        secs = toc(t);
        if r.accepted
            a = r.metrics;
            fprintf('    ACCEPTED -> cx%d th%d no%d bn%d ov%d  (%.1fs, %s)\n', ...
                a.numCrossings, a.numLinesCrossingBlocks, a.numNonOrthogonalSegments, ...
                a.numBends, a.numBlockOverlaps, secs, r.strategy);
        else
            fprintf('    left alone (%.1fs): %s\n', secs, r.reason);
        end
    catch ME
        fprintf('    ERROR %s\n', ME.message);
    end
    bdclose('all');
end
end
