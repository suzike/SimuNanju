function profile_layout(models)
%PROFILE_LAYOUT Where does the layout time go for one model?
arguments
    models (1,:) string = ["slrgex_stt_boiler","slrgex_sf_climate_control","slrgex_f14"]
end
demos=fullfile(matlabroot,'toolbox','rptgenext','rptgenextdemos');
old=path; pg=onCleanup(@() path(old)); addpath(demos); %#ok<NASGU>
st=rng; rg=onCleanup(@() rng(st)); %#ok<NASGU>
for i=1:numel(models)
    m=char(models(i)); [~,tag]=fileparts(tempname); base=matlab.lang.makeValidName(['snj_pf_' tag]);
    work=tempname; mkdir(work); cw=onCleanup(@() rmdir(work,'s')); %#ok<NASGU>
    f=fullfile(work,[base '.slx']); copyfile(fullfile(demos,[m '.slx']),f); fileattrib(f,'+w');
    if isfile(fullfile(demos,[m '.sldd'])), copyfile(fullfile(demos,[m '.sldd']),work); end
    h=load_system(f); owner=onCleanup(@()close_system(h,0)); name=get_param(h,'Name'); rng(7,'twister');
    bl=find_system(name,'SearchDepth',1,'Type','block');
    for k=1:numel(bl)
        p=get_param(bl{k},'Position'); xy=[20+round(rand*900),20+round(rand*700)];
        set_param(bl{k},'Position',[xy xy+p(3:4)-p(1:2)]);
    end
    save_system(h,'SaveDirtyReferencedModels','off'); clear owner;
    h=load_system(f); owner=onCleanup(@()close_system(h,0)); name=get_param(h,'Name');
    tic; r=simunanju.previewLayout(name,'OutputDir',work,'ForceReevaluate',true,'OpenPreview',false); total=toc;
    ntr=numel(r.trials);
    secs=[r.trials.seconds];
    accepted=nnz([r.trials.accepted]);
    early='';
    if isfield(r,'earlyStop') && r.earlyStop, early=' earlyStop'; end
    fprintf('%-30s %5.1fs  trials %d (accepted %d)  sum %.1fs  sweeps %d%s\n', ...
        m,total,ntr,accepted,sum(secs),numel(r.stability.history),early);
    if ~isempty(secs)
        fprintf('    per-trial: min %.2f  median %.2f  max %.2f\n', ...
            min(secs),median(secs),max(secs));
        [~,ord]=sort(secs,'descend'); top=min(3,numel(ord));
        for j=1:top
            fprintf('      %-24s %.2fs %s\n',r.trials(ord(j)).strategy,r.trials(ord(j)).seconds, ...
                r.trials(ord(j)).reason);
        end
    end
    clear owner; clear cw
end
end
