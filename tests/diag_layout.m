function diag_layout(models)
%DIAG_LAYOUT Where do the remaining crossings and bends come from?
% For each model: run the engine on a scrambled copy, then report
%   - the distribution of bends per line and the extra bends over the
%     straight-line minimum (orthogonal minimum is 0 if ports share y, else 2)
%   - how many connected port pairs are within a small dy (alignment opportunity)
%   - which nets carry the crossings
arguments
    models (1,:) string = ["slrgex_fuelsys","slrgex_vdp","slrgex_radar_eml", ...
        "slrgex_sf_car","slrgex_sf_climate_control","slrgex_f14"]
end
demos=fullfile(matlabroot,'toolbox','rptgenext','rptgenextdemos');
old=path; pg=onCleanup(@() path(old)); addpath(demos); %#ok<NASGU>
st=rng; rg=onCleanup(@() rng(st)); %#ok<NASGU>
for i=1:numel(models)
    m=char(models(i)); [~,tag]=fileparts(tempname); base=matlab.lang.makeValidName(['snj_dg_' tag]);
    work=tempname; mkdir(work); cw=onCleanup(@() rmdir(work,'s')); %#ok<NASGU>
    f=fullfile(work,[base '.slx']); copyfile(fullfile(demos,[m '.slx']),f); fileattrib(f,'+w');
    if isfile(fullfile(demos,[m '.sldd'])), copyfile(fullfile(demos,[m '.sldd']),work); end
    h=load_system(f); name=get_param(h,'Name'); rng(7,'twister');
    bl=find_system(name,'SearchDepth',1,'Type','block');
    for k=1:numel(bl)
        p=get_param(bl{k},'Position'); xy=[20+round(rand*900),20+round(rand*700)];
        set_param(bl{k},'Position',[xy xy+p(3:4)-p(1:2)]);
    end
    save_system(h,'SaveDirtyReferencedModels','off'); close_system(h,0);
    h=load_system(f); name=get_param(h,'Name');
    r=simunanju.previewLayout(name,'OutputDir',work,'ForceReevaluate',true,'OpenPreview',false);
    if ~r.accepted
        fprintf('%s: NO OUTPUT (%s)\n',m,r.reason); bdclose('all'); delete(cw); continue
    end
    pv=load_system(r.file); sc=r.previewScope;
    g=simunanju.layout.buildGraph(sc);
    pos=cell2mat(cellfun(@(p)get_param(p,'Position'),g.blocks(:),'UniformOutput',false));
    % --- alignment opportunity: connected port pairs with small dy ---
    opp=0; oppAbs=0;
    for k=1:size(g.edges,1)
        a=g.edges(k,1); b=g.edges(k,2); ju=g.edges(k,3); iv=g.edges(k,4);
        ya=pos(a,2)+g.outOffset{a}(ju); yb=pos(b,2)+g.inOffset{b}(iv);
        d=yb-ya;
        if abs(d)>0.5 && abs(d)<=12, opp=opp+1; oppAbs=oppAbs+abs(d); end
    end
    % --- bends per line and the orthogonal minimum ---
    ls=find_system(sc,'SearchDepth',1,'FindAll','on','Type','line');
    bends=zeros(numel(ls),1); minB=zeros(numel(ls),1);
    for k=1:numel(ls)
        p=double(get_param(ls(k),'Points')); d=diff(p,1,1);
        d=d(any(abs(d)>0.5,2),:);
        if size(d,1)>=2
            u=d(1:end-1,:); v=d(2:end,:);
            bends(k)=nnz(abs(u(:,1).*v(:,2)-u(:,2).*v(:,1))>sum(u.*v,2));
        end
        if size(p,1)>=2, minB(k)=double(abs(p(1,2)-p(end,2))>0.5)*2; end
    end
    extra=sum(max(0,bends-minB));
    fprintf('%-30s cx%-3d bn%-4d extraBends%-4d | near-miss pairs %d (sum |dy| %d)\n', ...
        m,r.metrics.numCrossings,r.metrics.numBends,extra,opp,oppAbs);
    fprintf('    bends per line: max %d, >2: %d lines, >4: %d lines\n', ...
        max([0;bends]),nnz(bends>2),nnz(bends>4));
    close_system(pv,0); bdclose('all'); delete(cw);
end
end
