function rows = test_holdout_models()
%TEST_HOLDOUT_MODELS Generalisation check on MathWorks demos outside the six
% frozen comparison models, plus a different scramble seed (11). These cases
% are never used to select algorithm constants.

root = fileparts(fileparts(mfilename('fullpath')));
addpath(root);
demoDir = fullfile(matlabroot,'toolbox','rptgenext','rptgenextdemos');
cases = ["slrgex_stt_boiler","slrgex_slexLawOfLargeNumbersExample", ...
    "slrgex_cfunction","slrgex_fuelsys_fuel_rate_control","slrgex_ccaller"];
rows = struct('model',{},'blocks',{},'before',{},'after',{},'strategy',{},'seconds',{});
for c = 1:numel(cases)
    modelName = char(cases(c));
    source = fullfile(demoDir,[modelName '.slx']);
    if ~isfile(source), continue; end
    folder = tempname; mkdir(folder);
    [~,token] = fileparts(folder);
    name = ['snj_hold_' token(end-7:end)];
    file = fullfile(folder,[name '.slx']);
    copyfile(source,file); fileattrib(file,'+w');
    for d = dir(fullfile(demoDir,[modelName '.sldd'])).'
        copyfile(fullfile(d.folder,d.name),folder);
    end
    state = rng; restoreRng = onCleanup(@()rng(state)); %#ok<NASGU>
    h = load_system(file);
    blocks = find_system(name,'SearchDepth',1,'Type','block');
    rng(11,'twister');
    for k = 1:numel(blocks)
        p = get_param(blocks{k},'Position');
        xy = [20+round(rand*900),20+round(rand*700)];
        set_param(blocks{k},'Position',[xy xy+p(3:4)-p(1:2)]);
    end
    save_system(h,'SaveDirtyReferencedModels','off');
    [sem0,~] = simunanju.layout.diagramSignature(name);
    q0 = simunanju.metrics.layoutMetrics(name);
    out = fullfile(folder,'out'); mkdir(out);
    t = tic;
    try
        r = simunanju.previewLayout(name,'OutputDir',out,'OpenPreview',false, ...
            'Mode','auto','ForceReevaluate',true,'MaxSweeps',8);
        sec = toc(t);
        assert(r.accepted && isfile(r.file), ...
            '%s: no admissible native layout: %s',modelName,r.reason);
        h2 = load_system(r.file);
        [sem1,~] = simunanju.layout.diagramSignature(r.previewScope);
        q1 = simunanju.metrics.layoutMetrics(r.previewScope);
        close_system(h2,0);
        assert(isequaln(sem0,sem1), ...
            '%s: holdout layout changed endpoints or signal metadata.',modelName);
        assert(q1.numBlockOverlaps==0 && q1.numLinesCrossingBlocks==0 && ...
            q1.numNonOrthogonalSegments==0, ...
            '%s: holdout layout still has a hard geometric defect.',modelName);
        [pass,why] = simunanju.metrics.qualityGate(q0,q1,r.strategy);
        assert(pass,'%s: holdout did not pass the source quality gate: %s',modelName,why);
        rows(end+1) = struct('model',modelName,'blocks',q1.numBlocks, ...
            'before',q0,'after',q1,'strategy',char(r.strategy),'seconds',sec); %#ok<AGROW>
        fprintf('PASS %-42s x=%d b=%d near=%.0f len=%.0f %.1fs\n', ...
            modelName,q1.numCrossings,q1.numBends,q1.totalTooSmallLineLineDistance, ...
            q1.totalLineLength,sec);
    catch ME
        if bdIsLoaded(name), close_system(name,0); end
        rmdir(folder,'s');
        rethrow(ME);
    end
    if bdIsLoaded(name), close_system(name,0); end
    clear restoreRng
    rmdir(folder,'s');
end
assert(numel(rows) >= 3,'Expected at least three installed holdout models.');
fprintf('test_holdout_models: %d models passed\n',numel(rows));
end
