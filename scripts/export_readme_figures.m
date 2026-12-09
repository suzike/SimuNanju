function rows = export_readme_figures(outDir)
%EXPORT_README_FIGURES Export actual Simulink canvases, never the desktop.
% Run with the project root on the MATLAB path. Only uniquely named copies of
% the shipped models are edited. Output is staged before replacing the PNGs.
if nargin==0, outDir=fullfile(fileparts(fileparts(mfilename('fullpath'))),'docs','images'); end
models={'slrgex_stt_boiler','boiler'; 'slrgex_sf_climate_control','climate'};
demos=fullfile(matlabroot,'toolbox','rptgenext','rptgenextdemos');
oldPath=path; pathGuard=onCleanup(@() path(oldPath)); addpath(demos); %#ok<NASGU>
state=rng; rngGuard=onCleanup(@() rng(state)); %#ok<NASGU>
work=tempname; mkdir(work); cleanup=onCleanup(@() rmdir(work,'s')); %#ok<NASGU>
images=fullfile(work,'images'); mkdir(images);
for i=1:size(models,1)
    rows(i)=onePair(demos,models{i,1},models{i,2},work,images); %#ok<AGROW>
end
manifest=fullfile(images,'figures.json'); fid=fopen(manifest,'wt','n','UTF-8'); assert(fid>=0);
c=onCleanup(@() fclose(fid)); fprintf(fid,'%s\n',jsonencode(rows,'PrettyPrint',true)); clear c
if ~isfolder(outDir), mkdir(outDir); end
files=dir(images); for f=reshape(files(~[files.isdir]),1,[]), copyfile(fullfile(images,f.name),fullfile(outDir,f.name),'f'); end
end

function row=onePair(demos,model,stem,work,images)
src=fullfile(demos,[model '.slx']); assert(isfile(src),'Missing demo: %s',model);
[~,id]=fileparts(tempname); name=['snj_gallery_' id(end-11:end)];
assert(~bdIsLoaded(name) && isempty(which(name))); dst=fullfile(work,[name '.slx']);
copyfile(src,dst); fileattrib(dst,'+w'); h=load_system(dst); ch=onCleanup(@() close_system(h,0)); %#ok<NASGU>
original=simunanju.metrics.layoutMetrics(name); rng(7,'twister');
bs=find_system(name,'SearchDepth',1,'Type','block');
for k=1:numel(bs)
    p=get_param(bs{k},'Position'); xy=[20+round(rand*900),20+round(rand*700)];
    set_param(bs{k},'Position',[xy xy+p(3:4)-p(1:2)]);
end
save_system(h,'SaveDirtyReferencedModels','off'); clear ch
h=load_system(dst); ch=onCleanup(@() close_system(h,0)); %#ok<NASGU>
bytes=Simulink.getFileChecksum(dst);
r=simunanju.previewLayout(name,'Mode','auto','OutputDir',work,'ForceReevaluate',true,'OpenPreview',false);
assert(r.accepted,'%s: %s',model,r.reason); v=load_system(r.file); cv=onCleanup(@() close_system(v,0)); %#ok<NASGU>
assert(isequaln(simunanju.layout.diagramSignature(name),simunanju.layout.diagramSignature(r.previewScope)));
assert(strcmp(bytes,Simulink.getFileChecksum(dst)));
print(['-s' name],'-dpng','-r130',fullfile(images,[stem '-before.png']));
print(['-s' r.previewScope],'-dpng','-r130',fullfile(images,[stem '-after.png']));
fields={'numBlocks','numBlockOverlaps','numLinesCrossingBlocks','numNonOrthogonalSegments','numCrossings','numBends'};
keep=@(s) rmfield(s,setdiff(fieldnames(s),fields));
row=struct('model',model,'release',version('-release'),'seed',7,'strategy',r.strategy,...
    'inputFileChecksum',Simulink.getFileChecksum(src),'human',keep(original),'before',keep(r.baseline),'after',keep(r.metrics));
end
