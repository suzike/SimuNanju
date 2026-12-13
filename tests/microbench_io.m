function microbench_io(models)
%MICROBENCH_IO How much of a trial is copy+load versus measurement?
arguments
    models (1,:) string = ["slrgex_stt_boiler","slrgex_sf_climate_control"]
end
demos=fullfile(matlabroot,'toolbox','rptgenext','rptgenextdemos');
old=path; pg=onCleanup(@() path(old)); addpath(demos); %#ok<NASGU>
for i=1:numel(models)
    m=char(models(i)); [~,tag]=fileparts(tempname); base=matlab.lang.makeValidName(['snj_mb_' tag]);
    work=tempname; mkdir(work); cw=onCleanup(@() rmdir(work,'s')); %#ok<NASGU>
    src=fullfile(demos,[m '.slx']); f=fullfile(work,[base '.slx']); copyfile(src,f); fileattrib(f,'+w');
    if isfile(fullfile(demos,[m '.sldd'])), copyfile(fullfile(demos,[m '.sldd']),work); end
    % warm up file system and Simulink
    h=load_system(f); name=get_param(h,'Name'); close_system(h,0);
    n=6; tl=0; tm=0; tc=0; ts=0;
    for k=1:n
        target=sprintf('snj_io_%s_%d',tag(end-11:end),k);assert(~bdIsLoaded(target));
        file=fullfile(work,[target '.slx']);
        t0=tic; copyfile(f,file); tc=tc+toc(t0);
        t0=tic; h=load_system(file); tl=tl+toc(t0); owner=onCleanup(@()close_system(h,0));
        t0=tic; s=simunanju.metrics.layoutMetrics(get_param(h,'Name')); tm=tm+toc(t0);
        t0=tic; save_system(h,file,'SaveDirtyReferencedModels','off'); ts=ts+toc(t0);
        clear owner
    end
    fprintf('%-30s per trial: copy %.3fs  load %.3fs  metric %.3fs  save %.3fs  => %.3fs\n', ...
        m,tc/n,tl/n,tm/n,ts/n,(tc+tl+tm+ts)/n);
    fprintf('    blocks %d lines %d\n',s.numBlocks,s.numSignalLines);
    clear cw
end
end
