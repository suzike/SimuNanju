function test_more_pareto()
%TEST_MORE_PARETO Exercise strict native Pareto classification and negatives.
folder=string(tempname);mkdir(folder);cleanup=onCleanup(@()rmdir(folder,'s'));
names={"numBlockOverlaps","numLinesCrossingBlocks","numNonOrthogonalSegments","numCrossings","numBends","totalLineLength","layoutArea","layoutWidth","layoutHeight","totalTooSmallLineLineDistance","numSelfCrossingFeedbackLoops"};
q=struct('numBlockOverlaps',0,'numLinesCrossingBlocks',0,'numNonOrthogonalSegments',0,'numCrossings',1,'numBends',10,'totalLineLength',100,'layoutArea',1000,'layoutWidth',100,'layoutHeight',100,'totalTooSmallLineLineDistance',0,'numSelfCrossingFeedbackLoops',0);
template=struct('model','','reference',struct('status','ok','metrics',q),'native',struct('status','ok','reloadedMetrics',q));
rows=repmat(template,6,1);ids=["slrgex_fuelsys" "slrgex_f14" "slrgex_sf_car" "slrgex_sf_climate_control" "slrgex_vdp" "slrgex_radar_eml"];
for k=1:6,rows(k).model=ids(k);end
rows(1).native.reloadedMetrics.numCrossings=0;
rows(2).native.reloadedMetrics.numBends=11;
rows(3).native.reloadedMetrics.numCrossings=NaN;
rows(4).native.reloadedMetrics.numCrossings=1;
rows(5).native.reloadedMetrics.numCrossings=0;rows(5).native.reloadedMetrics.numBends=9;
rows(6).native.reloadedMetrics.totalLineLength=99;
m=struct('metricNames',{names},'cases',rows);f=fullfile(folder,'manifest.json');fid=fopen(f,'wt');fprintf(fid,'%s',jsonencode(m));fclose(fid);
r=check_more_pareto(f);
assert(strcmp(r.status,'FAIL_NATIVE_PARETO')&&~r.pass&&r.exactModelSet);
assert(strcmp(r.cases(1).status,'dominates')&&strcmp(r.cases(2).status,'dominated')&&strcmp(r.cases(3).status,'incomplete'));
assert(strcmp(r.cases(4).status,'equal')&&strcmp(r.cases(5).status,'dominates'));
% Duplicate IDs and a subset must be incomplete and cannot pass.
rows=rows(1:2);rows(2).model=rows(1).model;m=struct('cases',rows);f2=fullfile(folder,'duplicate.json');fid=fopen(f2,'wt');fprintf(fid,'%s',jsonencode(m));fclose(fid);r2=check_more_pareto(f2);assert(~r2.pass&&~r2.exactModelSet&&strcmp(r2.status,'INCOMPLETE'));
fprintf('test_more_pareto: all assertions passed\n');
end
