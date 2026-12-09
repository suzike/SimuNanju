function diag_crossings(models)
%DIAG_CROSSINGS Attribute routed crossings to interface nets or internal nets.
% Interface nets touch an Inport/Outport block (the auto-router owns them);
% internal nets are core-to-core and are candidates for the channel router.
arguments
    models (1,:) string = ["slrgex_fuelsys","slrgex_sf_car","slrgex_sf_climate_control", ...
        "slrgex_vdp","slrgex_f14"]
end
demos=fullfile(matlabroot,'toolbox','rptgenext','rptgenextdemos');
old=path; pg=onCleanup(@() path(old)); addpath(demos); %#ok<NASGU>
st=rng; rg=onCleanup(@() rng(st)); %#ok<NASGU>
for i=1:numel(models)
    m=char(models(i)); [~,tag]=fileparts(tempname); base=matlab.lang.makeValidName(['snj_dc_' tag]);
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
    if ~r.accepted, fprintf('%s: NO OUTPUT\n',m); bdclose('all'); delete(cw); continue; end
    pv=load_system(r.file); sc=r.previewScope;
    % classify every root tree as interface (touches a port block) or internal
    ls=find_system(sc,'SearchDepth',1,'FindAll','on','Type','line');
    seg=zeros(0,5); % x1 y1 x2 y2 treeId
    ifaceTree=false(numel(ls),1);
    for k=1:numel(ls)
        p=double(get_param(ls(k),'Points'));
        if size(p,1)>=2
            d=diff(p,1,1); idx=find(any(d~=0,2));
            if ~isempty(idx)
                seg=[seg; p(idx,:), p(idx+1,:), repmat(k,numel(idx),1)]; %#ok<AGROW>
            end
        end
        sp=get_param(ls(k),'SrcPortHandle'); dp=get_param(ls(k),'DstPortHandle');
        blocks={};
        if ~isempty(sp) && sp~=-1
            blocks{end+1,1}=get_param(sp,'Parent');
        end
        dp=dp(dp~=-1);
        for j=1:numel(dp)
            blocks{end+1,1}=get_param(dp(j),'Parent');
        end
        for b=reshape(blocks,1,[])
            t=get_param(b{1},'BlockType');
            if any(strcmp(t,{'Inport','Outport'})), ifaceTree(k)=true; end
        end
    end
    tot=0; iface=0; inter=0;
    for a=1:size(seg,1)
        for b=a+1:size(seg,1)
            if seg(a,5)==seg(b,5), continue; end
            d1=seg(a,3:4)-seg(a,1:2); d2=seg(b,3:4)-seg(b,1:2);
            den=d1(1)*d2(2)-d1(2)*d2(1);
            if den==0, continue; end
            q=seg(b,1:2)-seg(a,1:2);
            t=(q(1)*d2(2)-q(2)*d2(1))/den; u=(q(1)*d1(2)-q(2)*d1(1))/den;
            if t>0.01&&t<0.99&&u>0.01&&u<0.99
                tot=tot+1;
                bothIface=ifaceTree(seg(a,5))||ifaceTree(seg(b,5));
                if bothIface, iface=iface+1; else, inter=inter+1; end
            end
        end
    end
    fprintf('%-30s crossings %d = interface %d + internal %d\n',m,tot,iface,inter);
    close_system(pv,0); bdclose('all'); delete(cw);
end
end
