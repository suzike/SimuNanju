function rows = render_article_figures(outDir)
%RENDER_ARTICLE_FIGURES Before/after canvases for the WeChat article.
%   Uses the installed 1.7.0. Protocol is the article's: keep the shipped
%   demo's block sizes, move every block to a seeded random spot (seed 7,
%   20-920 x 20-720), then run 自动布局. Annotations are removed from the
%   throw-away copy so the picture shows layout, not title banners.
%
%   Output (grayscale, matching the article):
%     <stem>-before-bw.png, <stem>-after-bw.png
%     <stem>-core-bw.png   (only for models listed in CROPS)
%     article-figures.json (metrics, strategy, crop boxes)
if nargin==0
    outDir=fullfile(fileparts(fileparts(mfilename('fullpath'))),'docs','images');
end
root=fileparts(fileparts(mfilename('fullpath')));
addpath(root);
models={'slrgex_sf_climate_control','climate'; ...
        'slrgex_fuelsys_fuel_rate_control','fuel_rate'; ...
        'slrgex_stt_boiler','boiler'; ...
        'slrgex_slexLawOfLargeNumbersExample','law'};
% Core-region crop for climate: controller + actuators + accumulators.
CROPS=struct('climate',{{'ClimateController','Cooler','Heater','Humidifier','addh'}});
demos=fullfile(matlabroot,'toolbox','rptgenext','rptgenextdemos');
oldPath=path; pathGuard=onCleanup(@() path(oldPath)); %#ok<NASGU>
addpath(demos);
state=rng; rngGuard=onCleanup(@() rng(state)); %#ok<NASGU>
work=tempname; mkdir(work); cleanup=onCleanup(@() rmdir(work,'s')); %#ok<NASGU>
raw=fullfile(work,'raw'); mkdir(raw);
rows=struct('model',{},'stem',{},'strategy',{},'human',{},'before',{},'after',{});
for i=1:size(models,1)
    rows(i)=onePair(demos,models{i,1},models{i,2},work,raw,outDir,CROPS); %#ok<AGROW>
end
fid=fopen(fullfile(outDir,'article-figures.json'),'wt','n','UTF-8'); assert(fid>=0);
fprintf(fid,'%s\n',jsonencode(rows,'PrettyPrint',true)); fclose(fid);
end

function row=onePair(demos,model,stem,work,raw,outDir,CROPS)
src=fullfile(demos,[model '.slx']); assert(isfile(src),'Missing demo: %s',model);
[~,id]=fileparts(tempname); name=['snj_a_' id(end-9:end)];
assert(~bdIsLoaded(name) && isempty(which(name)));
dst=fullfile(work,[name '.slx']); copyfile(src,dst); fileattrib(dst,'+w');
sd=dir(fullfile(demos,'*.sldd'));
for k=1:numel(sd), copyfile(fullfile(demos,sd(k).name),work); end
h=load_system(dst); ch=onCleanup(@() close_system(h,0)); %#ok<NASGU>
stripAnnotations(name);
human=simunanju.metrics.layoutMetrics(name);
rng(7,'twister');
bs=find_system(name,'SearchDepth',1,'Type','block');
for k=1:numel(bs)
    p=get_param(bs{k},'Position');
    xy=[20+round(rand*900),20+round(rand*700)];
    set_param(bs{k},'Position',[xy xy+p(3:4)-p(1:2)]);
end
save_system(h,'SaveDirtyReferencedModels','off'); clear ch
h=load_system(dst); ch=onCleanup(@() close_system(h,0)); %#ok<NASGU>
stripAnnotations(name);
beforePng=fullfile(raw,[stem '-before.png']);
print(['-s' name],'-dpng','-r150',beforePng);
r=simunanju.previewLayout(name,'Mode','auto','OutputDir',work,'ForceReevaluate',true,'OpenPreview',false);
fprintf('%s accepted=%d strategy=%s\n',stem,r.accepted,r.strategy);
assert(r.accepted,'%s: %s',model,r.reason);
v=load_system(r.file); cv=onCleanup(@() close_system(v,0)); %#ok<NASGU>
stripAnnotations(r.previewScope);
afterPng=fullfile(raw,[stem '-after.png']);
print(['-s' r.previewScope],'-dpng','-r150',afterPng);
toGray(beforePng,fullfile(outDir,[stem '-before-bw.png']));
toGray(afterPng,fullfile(outDir,[stem '-after-bw.png']));
if isfield(CROPS,stem)
    cropCore(r.previewScope,CROPS.(stem),afterPng,fullfile(outDir,[stem '-core-bw.png']));
end
fields={'numBlocks','numBlockOverlaps','numLinesCrossingBlocks','numNonOrthogonalSegments','numCrossings','numBends'};
keep=@(s) rmfield(s,setdiff(fieldnames(s),fields));
row=struct('model',model,'stem',stem,'strategy',r.strategy, ...
    'human',keep(human),'before',keep(r.baseline),'after',keep(r.metrics));
end

function stripAnnotations(scope)
h=find_system(scope,'FindAll','on','Type','annotation');
for k=1:numel(h), try, delete(h(k)); catch, end, end
end

function toGray(src,dst)
img=imread(src); if ndims(img)==3, img=uint8(mean(img,3)); end
imwrite(img,dst);
end

function cropCore(scope,names,srcPng,dstPng)
img=imread(srcPng); if ndims(img)==3, img=uint8(mean(img,3)); end
% Model extent of all content: blocks plus line points.
bs=find_system(scope,'SearchDepth',1,'Type','block'); bs=bs(~strcmp(bs,scope));
P=get_param(bs,'Position'); if iscell(P), P=cell2mat(P); end
lo=[min(P(:,1)) min(P(:,2))]; hi=[max(P(:,3)) max(P(:,4))];
ls=find_system(scope,'FindAll','on','Type','line');
for k=1:numel(ls)
    Q=get_param(ls(k),'Points');
    if isempty(Q), continue; end
    lo=min(lo,min(Q,[],1)); hi=max(hi,max(Q,[],1));
end
% Pixel extent of the drawing: non-white bounding box.
mask=img<250; [rr,cc]=find(mask);
pxLo=[min(cc) min(rr)]; pxHi=[max(cc) max(rr)];
sx=(pxHi(1)-pxLo(1)+1)/max(1,hi(1)-lo(1)+1);
sy=(pxHi(2)-pxLo(2)+1)/max(1,hi(2)-lo(2)+1);
% Core box from the named blocks, padded.
coreLo=inf(1,2); coreHi=-inf(1,2);
for k=1:numel(names)
    b=[scope '/' names{k}];
    if getSimulinkBlockHandle(b)>0
        p=get_param(b,'Position');
        coreLo=min(coreLo,p(1:2)); coreHi=max(coreHi,p(3:4));
    end
end
assert(all(isfinite(coreLo)),'No core blocks found in %s',scope);
pad=30; coreLo=coreLo-pad; coreHi=coreHi+pad;
x=[round(pxLo(1)+(coreLo(1)-lo(1))*sx), round(pxHi(1)+(coreHi(1)-hi(1))*sx)];
y=[round(pxLo(2)+(coreLo(2)-lo(2))*sy), round(pxHi(2)+(coreHi(2)-hi(2))*sy)];
x=max(1,[x(1) x(2)]); y=max(1,[y(1) y(2)]);
x(2)=min(size(img,2),x(2)); y(2)=min(size(img,1),y(2));
imwrite(img(y(1):y(2),x(1):x(2)),dstPng);
end
