function test_more_pareto()
folder=string(tempname); mkdir(folder); cleanup=onCleanup(@()rmdir(folder,'s')); names={"a","b","c"};
q=struct('numBlockOverlaps',0,'numLinesCrossingBlocks',0,'numNonOrthogonalSegments',0,'numCrossings',1,'numBends',10,'totalLineLength',100,'layoutArea',1000,'layoutWidth',100,'layoutHeight',100,'totalTooSmallLineLineDistance',0,'numSelfCrossingFeedbackLoops',0);
template=struct('model','','more',struct('status','ok','metrics',q),'simunanju',struct('status','ok','metrics',q));
rows=repmat(template,3,1); for k=1:3, rows(k)=template; rows(k).model=names{k}; end;
rows(1).simunanju.metrics.numCrossings=0; rows(2).simunanju.metrics.numBends=11; rows(3).simunanju.metrics.numCrossings=NaN;
m=struct('metricNames',fieldnames(q),'cases',rows); f=fullfile(folder,'manifest.json'); fid=fopen(f,'wt'); fprintf(fid,'%s',jsonencode(m)); fclose(fid);
r=check_more_pareto(f); assert(strcmp(r.status,'UNVERIFIED')&&~r.pass); assert(strcmp(r.cases(1).status,'dominates')&&strcmp(r.cases(2).status,'dominated')&&strcmp(r.cases(3).status,'incomplete')); fprintf('test_more_pareto: all assertions passed\n');
end
