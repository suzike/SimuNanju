function evidence = test_general_models(outDir)
%TEST_GENERAL_MODELS Recover scrambled layouts of real, structurally different models.
% Uses the Report Generator demo models shipped with MATLAB: an aerospace
% airframe, a Stateflow climate controller and a fuel system with a shared data
% dictionary. Each model is copied, its top-level block positions are scrambled
% deterministically, then the public Auto Layout portfolio must publish a copy
% that is no worse than the scrambled input on overlaps, through-block lines,
% diagonals and crossings, with at least one strict improvement. The semantic
% signature must survive. Missing demo files are skipped, not failed.
arguments
    outDir (1,1) string = string(fullfile(tempdir,'SimuNanjuGeneral'))
end
if ~isfolder(outDir), [ok,msg]=mkdir(outDir); assert(ok,'%s',msg); end
demoDir=fullfile(matlabroot,'toolbox','rptgenext','rptgenextdemos');
assert(isfolder(demoDir),'Report Generator demo folder is missing.');
addpath(demoDir); % model callbacks (e.g. slrgex_f14dat) live here
cases={ 'slrgex_f14.slx',7; 'slrgex_sf_climate_control.slx',7; 'slrgex_fuelsys.slx',7; ...
    'slrgex_stt_boiler.slx',7; 'slrgex_sf_car.slx',7; 'slrgex_vdp.slx',7; ...
    'slrgex_slexLawOfLargeNumbersExample.slx',7 };
evidence=struct('model',{},'blocks',{},'before',{},'after',{},'strategy',{},'elapsed',{}, 'skipped',{});
for c=1:size(cases,1)
    name=cases{c,1}; seed=cases{c,2};
    src=fullfile(demoDir,name);
    if ~isfile(src)
        fprintf('SKIP %s (not installed)\n',name);
        evidence(end+1)=struct('model',name,'blocks',0,'before',[],'after',[],'strategy','','elapsed',0,'skipped',true); %#ok<AGROW>
        continue
    end
    folder=tempname(char(outDir)); mkdir(folder);
    [~,base,ext]=fileparts(name); dd=fullfile(demoDir,[base '.sldd']);
    % A unique file name avoids shadowing the demo model that is on the path.
    [~,token]=fileparts(folder);
    dst=fullfile(folder,['snj_gen_' token(end-10:end) '_' regexprep(base,'[^A-Za-z0-9]','') ext]);
    copyfile(src,dst); fileattrib(dst,'+w');
    if isfile(dd), copyfile(dd,fullfile(folder,[base '.sldd'])); end
    h=load_system(dst); firstLoad=onCleanup(@()close_system(h,0));
    model=get_param(h,'Name'); clean=simunanju.metrics.layoutMetrics(model);
    rng(seed); blocks=find_system(model,'SearchDepth',1,'Type','Block');
    for k=1:numel(blocks)
        p=get_param(blocks{k},'Position'); w=p(3)-p(1); ht=p(4)-p(2);
        x=20+round(rand*900); y=20+round(rand*700);
        set_param(blocks{k},'Position',[x y x+w y+ht]);
    end
    save_system(h,'SaveDirtyReferencedModels','off'); clear firstLoad
    h=load_system(dst); sourceGuard=onCleanup(@()close_system(h,0));
    model=get_param(h,'Name'); scrambled=simunanju.metrics.layoutMetrics(model);
    signature=simunanju.layout.diagramSignature(model);
    bytes=readBytes(dst);
    if scrambled.numBlockOverlaps==0 && scrambled.numLinesCrossingBlocks==0 && ...
            scrambled.numNonOrthogonalSegments==0 && scrambled.numCrossings==0
        fprintf('SKIP %s (scrambled layout already has no routing defect)\n',name);
        clear sourceGuard
        evidence(end+1)=struct('model',name,'blocks',scrambled.numBlocks,'before',scrambled,'after',scrambled, ...
            'strategy','','elapsed',0,'skipped',true); %#ok<AGROW>
        continue
    end
    tic; r=simunanju.previewLayout(model,'OutputDir',folder,'OpenPreview',false,'Mode','auto','ForceReevaluate',true); secs=toc;
    assert(r.accepted,'%s: no admissible layout: %s',name,r.reason);
    assert(isequal(bytes,readBytes(dst)),'%s: scrambled source was modified.',name);
    preview=load_system(r.file); previewGuard=onCleanup(@()close_system(preview,0));
    scopes=r.previewScope;
    assert(isequaln(signature,simunanju.layout.diagramSignature(scopes)),'%s: semantics changed.',name);
    a=r.metrics;
    assert(a.numBlockOverlaps<=scrambled.numBlockOverlaps && a.numLinesCrossingBlocks<=scrambled.numLinesCrossingBlocks && ...
        a.numNonOrthogonalSegments<=scrambled.numNonOrthogonalSegments && a.numCrossings<=scrambled.numCrossings && ...
        (a.numBlockOverlaps<scrambled.numBlockOverlaps || a.numLinesCrossingBlocks<scrambled.numLinesCrossingBlocks || ...
         a.numNonOrthogonalSegments<scrambled.numNonOrthogonalSegments || a.numCrossings<scrambled.numCrossings), ...
        '%s: published layout is not a strict routing improvement.',name);
    clear previewGuard sourceGuard
    fprintf('PASS %-32s %3d blocks: overlap %d->%d, through %d->%d, nonorth %d->%d, cross %d->%d, bends %d->%d, %.1fs\n', ...
        name,a.numBlocks,scrambled.numBlockOverlaps,a.numBlockOverlaps,scrambled.numLinesCrossingBlocks,a.numLinesCrossingBlocks, ...
        scrambled.numNonOrthogonalSegments,a.numNonOrthogonalSegments,scrambled.numCrossings,a.numCrossings, ...
        scrambled.numBends,a.numBends,secs);
    evidence(end+1)=struct('model',name,'blocks',a.numBlocks,'before',scrambled,'after',a, ...
        'strategy',r.strategy,'elapsed',secs,'skipped',false); %#ok<AGROW>
    assert(clean.numBlocks==a.numBlocks,'%s: block count changed.',name);
end
f=fopen(fullfile(outDir,'general_models.json'),'wt','n','UTF-8'); assert(f>=0);
c=onCleanup(@() fclose(f));
fprintf(f,'%s\n',jsonencode(evidence,'PrettyPrint',true));
fprintf('test_general_models: %d models passed\n',nnz(~[evidence.skipped]));
end

function bytes=readBytes(file)
f=fopen(file,'rb'); assert(f>=0); c=onCleanup(@() fclose(f));
bytes=fread(f,inf,'*uint8');
end
