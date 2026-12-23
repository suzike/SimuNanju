function rows=test_more_backend_matrix(outDir,models)
%TEST_MORE_BACKEND_MATRIX Run explicit MoRe backend on the six comparison demos.
arguments
    outDir (1,1) string = string(fullfile(tempdir,'snj_more_backend_matrix'))
    models string = ["slrgex_fuelsys","slrgex_f14","slrgex_sf_car", ...
        "slrgex_sf_climate_control","slrgex_vdp","slrgex_radar_eml"]
end
assert(strcmp(version('-release'),'2023b'),'Run this matrix in R2023b.');
demos=fullfile(matlabroot,'toolbox','rptgenext','rptgenextdemos');
if ~isfolder(outDir),mkdir(outDir);end
rows=repmat(struct('model','','accepted',false,'metrics',[],'reason',''),numel(models),1);
for k=1:numel(models)
    name=char(models(k)); rows(k).model=name; src=fullfile(demos,[name '.slx']);
    if ~isfile(src), rows(k).reason='demo not installed'; continue; end
    token=regexprep(char(java.util.UUID.randomUUID),'-',''); folder=fullfile(outDir,[name '_' token]);mkdir(folder);
    for d=dir(fullfile(demos,'*.sldd')).',copyfile(fullfile(d.folder,d.name),folder);end
    source=fullfile(folder,'source.slx');copyfile(src,source);h=load_system(source);m=get_param(h,'Name');
    bl=find_system(m,'SearchDepth',1,'Type','block');rng(7,'twister');
    for i=1:numel(bl),p=get_param(bl{i},'Position');xy=[20+round(rand*900) 20+round(rand*700)];set_param(bl{i},'Position',[xy xy+p(3:4)-p(1:2)]);end
    save_system(h,'SaveDirtyReferencedModels','off');close_system(h,0);h=load_system(source);m=get_param(h,'Name');
    try
        r=simunanju.previewMoreLayout(m,'OutputDir',folder,'OpenPreview',false); rows(k).accepted=r.accepted;rows(k).reason=r.reason;
        if r.accepted,rows(k).metrics=r.metrics;end
    catch ME,rows(k).reason=ME.message;end
    if bdIsLoaded(m),close_system(m,0);end
end
f=fopen(fullfile(outDir,'more_backend_matrix.json'),'wt','n','UTF-8');c=onCleanup(@()fclose(f));fprintf(f,'%s\n',jsonencode(rows,'PrettyPrint',true));
assert(all([rows.accepted]),'At least one MoRe backend case failed.');
end
