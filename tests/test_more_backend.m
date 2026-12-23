function test_more_backend()
%TEST_MORE_BACKEND R2023b smoke test for the explicit licensed MoRe backend.
assert(strcmp(version('-release'),'2023b'),'Run this backend test in R2023b.');
assert(~isempty(which('mes.more.api.autoLayout')),'MoRe API is unavailable.');
demos=fullfile(matlabroot,'toolbox','rptgenext','rptgenextdemos');
src=fullfile(demos,'slrgex_fuelsys.slx'); folder=tempname; mkdir(folder); cleanup=onCleanup(@()rmdir(folder,'s'));
token=regexprep(char(java.util.UUID.randomUUID),'-',''); sourceFile=fullfile(folder,['fuel_source_' token '.slx']); copyfile(src,sourceFile); for d=dir(fullfile(demos,'*.sldd')).',copyfile(fullfile(d.folder,d.name),folder);end
h=load_system(sourceFile); m=get_param(h,'Name'); blocks=find_system(m,'SearchDepth',1,'Type','block'); rng(7,'twister');
for k=1:numel(blocks),p=get_param(blocks{k},'Position');xy=[20+round(rand*900) 20+round(rand*700)];set_param(blocks{k},'Position',[xy xy+p(3:4)-p(1:2)]);end
save_system(h,'SaveDirtyReferencedModels','off');close_system(h,0);h=load_system(sourceFile);m=get_param(h,'Name');
r=simunanju.previewMoreLayout(m,'OutputDir',folder,'OpenPreview',false); assert(r.accepted,'%s',r.reason);
q=r.metrics; assert(q.numBlockOverlaps==0 && q.numLinesCrossingBlocks==0 && q.numNonOrthogonalSegments==0 && ...
    q.totalTooSmallLineLineDistance==0 && q.numCrossings<=5 && q.numBends<=35,'%s',r.reason);
assert(isfield(r,'writebackSupported') && (islogical(r.writebackSupported) || isnumeric(r.writebackSupported)));
close_system(h,0); fprintf('test_more_backend: MoRe fuelsys backend output verified\n');
end
