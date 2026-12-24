function rows = export_readme_figures(outDir)
%EXPORT_README_FIGURES Export current R2023b canvases for the README.
% Every canvas comes from a uniquely named private copy of a shipped model.
% The source file is never edited. Outputs are staged and copied only after
% all model, semantic and source-integrity assertions succeed.
if nargin==0
    outDir=fullfile(fileparts(fileparts(mfilename('fullpath'))),'docs','images');
end
models={'slrgex_fuelsys','fuelsys'; ...
        'slrgex_f14','f14'; ...
        'slrgex_sf_car','sf_car'; ...
        'slrgex_sf_climate_control','climate'; ...
        'slrgex_vdp','vdp'; ...
        'slrgex_radar_eml','radar_eml'};
demos=fullfile(matlabroot,'toolbox','rptgenext','rptgenextdemos');
oldPath=path; pathGuard=onCleanup(@()path(oldPath)); %#ok<NASGU>
addpath(demos);
state=rng; rngGuard=onCleanup(@()rng(state)); %#ok<NASGU>
work=tempname; mkdir(work); cleanup=onCleanup(@()rmdir(work,'s')); %#ok<NASGU>
images=fullfile(work,'images'); mkdir(images);
rows=struct('model',{},'stem',{},'release',{},'seed',{}, ...
    'sourceFileChecksum',{},'inputFileChecksum',{}, ...
    'input',{},'complete',{},'checks',{});
for i=1:size(models,1)
    rows(i)=oneModel(demos,models{i,1},models{i,2},work,images); %#ok<AGROW>
end
manifest=fullfile(images,'figures.json');
fid=fopen(manifest,'wt','n','UTF-8'); assert(fid>=0);
c=onCleanup(@()fclose(fid));
fprintf(fid,'%s\n',jsonencode(rows,'PrettyPrint',true)); clear c
if ~isfolder(outDir), mkdir(outDir); end
files=dir(images);
for f=reshape(files(~[files.isdir]),1,[])
    copyfile(fullfile(images,f.name),fullfile(outDir,f.name),'f');
end
end

function row=oneModel(demos,model,stem,work,images)
src=fullfile(demos,[model '.slx']); assert(isfile(src),'Missing demo: %s',model);
[~,id]=fileparts(tempname); name=['snj_gallery_' id(end-11:end)];
assert(~bdIsLoaded(name) && isempty(which(name)));
dst=fullfile(work,[name '.slx']); copyfile(src,dst); fileattrib(dst,'+w');
for d=dir(fullfile(demos,'*.sldd')).'
    copyfile(fullfile(d.folder,d.name),work);
end
h=load_system(dst); ch=onCleanup(@()close_system(h,0)); %#ok<NASGU>
sourceChecksum=Simulink.getFileChecksum(src);
rng(7,'twister');
bs=find_system(name,'SearchDepth',1,'Type','block');
for k=1:numel(bs)
    p=get_param(bs{k},'Position');
    xy=[20+round(rand*900),20+round(rand*700)];
    set_param(bs{k},'Position',[xy xy+p(3:4)-p(1:2)]);
end
save_system(h,'SaveDirtyReferencedModels','off');
inputMetrics=simunanju.metrics.layoutMetrics(name);
semantic=simunanju.layout.diagramSignature(name);
print(['-s' name],'-dpng','-r130',fullfile(images,[stem '-before.png']));
inputChecksum=Simulink.getFileChecksum(dst);

completeDir=fullfile(work,[stem '-complete']); mkdir(completeDir);
complete=simunanju.previewLayout(name,'Mode','complete','OutputDir',completeDir, ...
    'ForceReevaluate',true,'OpenPreview',false);
assert(complete.accepted,'%s complete: %s',model,complete.reason);
assert(strcmp(inputChecksum,Simulink.getFileChecksum(dst)), ...
    '%s complete preview modified its scrambled source.',model);
[completeMetrics,completeSemantic]=measureAndPrint(complete.file,complete.previewScope, ...
    fullfile(images,[stem '-complete.png']));
assert(isequaln(completeSemantic,semantic));
unchanged=strcmp(sourceChecksum,Simulink.getFileChecksum(src));
assert(unchanged,'%s shipped demo file was modified.',model);

fields={'numBlocks','numBlockOverlaps','numLinesCrossingBlocks', ...
    'numNonOrthogonalSegments','numCrossings','numBends', ...
    'totalTooSmallLineLineDistance','totalLineLength','layoutArea', ...
    'layoutWidth','layoutHeight'};
keep=@(s) rmfield(s,setdiff(fieldnames(s),fields));
checks=struct('originalSourceUnchanged',unchanged, ...
    'inputChecksumStable',strcmp(inputChecksum,Simulink.getFileChecksum(dst)), ...
    'semanticPreserved',isequaln(completeSemantic,semantic), ...
    'savedAndReopened',complete.stability.verified, ...
    'screenshotsExported',isfile(fullfile(images,[stem '-before.png'])) && ...
        isfile(fullfile(images,[stem '-complete.png'])));
row=struct('model',model,'stem',stem,'release',version('-release'),'seed',7, ...
    'sourceFileChecksum',sourceChecksum,'inputFileChecksum',inputChecksum, ...
    'input',keep(inputMetrics), ...
    'complete',struct('strategy',char(complete.reason),'metrics',keep(completeMetrics)), ...
    'checks',checks);
end

function [metrics,semantic]=measureAndPrint(file,scope,png)
h=load_system(file); guard=onCleanup(@()close_system(h,0)); %#ok<NASGU>
metrics=simunanju.metrics.layoutMetrics(scope);
semantic=simunanju.layout.diagramSignature(scope);
print(['-s' scope],'-dpng','-r130',png);
end
