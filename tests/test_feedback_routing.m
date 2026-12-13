function test_feedback_routing()
%TEST_FEEDBACK_ROUTING Whole right-to-left nets must not gain crossings.
% The fixture puts a forward line exactly where the bottom-lane entry channel
% would cross it; the router must choose the top lane (or revert), never accept
% a lane that adds crossings.
assert(strcmp(version('-release'),'2023b'),'This regression targets R2023b.');
work=tempname; [ok,msg]=mkdir(work); assert(ok,'%s',msg);
cleanWork=onCleanup(@() rmdir(work,'s')); %#ok<NASGU>
[~,id]=fileparts(tempname); tag=id(end-11:end);
mdl=matlab.lang.makeValidName(['snj_fbr_' tag]); f=fullfile(work,[mdl '.slx']);
h=new_system(mdl,'Model','ErrorIfShadowed'); c1=onCleanup(@() close_system(mdl,0)); %#ok<NASGU>
s=[mdl '/Lanes']; add_block('built-in/SubSystem',s);
add_block('built-in/Inport',[s '/in'],'Position',[20 100 50 114]);
add_block('built-in/Sum',[s '/sum'],'Inputs','++','Position',[120 95 150 125]);
add_block('built-in/Gain',[s '/gain'],'Position',[220 95 260 125]);
add_block('built-in/UnitDelay',[s '/delay'],'Position',[330 95 370 125]);
add_block('built-in/Constant',[s '/c'],'Position',[60 160 90 180]);
add_block('built-in/Terminator',[s '/t'],'Position',[280 160 300 180]);
add_line(s,'in/1','sum/1','autorouting','on');
add_line(s,'sum/1','gain/1','autorouting','on');
add_line(s,'gain/1','delay/1','autorouting','on');
lc=add_line(s,'c/1','t/1','autorouting','off');
set_param(lc,'Points',[95 170; 275 170]);   % forward net across the lane entry x
l=add_line(s,'delay/1','sum/2','autorouting','on');
p=double(get_param(l,'Points'));
set_param(l,'Points',[p(1,:); p(1,1)+20 p(1,2); p(1,1)+20 60; 100 60; 100 p(end,2); p(end,:)]);
save_system(h,f); close_system(mdl,0); clear c1;
h=load_system(f); c2=onCleanup(@() close_system(get_param(h,'Name'),0)); %#ok<NASGU>
s=[get_param(h,'Name') '/Lanes'];
[sem,~]=simunanju.layout.diagramSignature(s);
before=simunanju.metrics.layoutMetrics(s);
r=simunanju.layout.routeFeedbackLanes(s);
after=simunanju.metrics.layoutMetrics(s);
fprintf('feedback routing: nets=%d changed=%d reverted=%d top=%d crossings %d->%d\n', ...
    r.nets,r.changed,r.reverted,r.top,before.numCrossings,after.numCrossings);
assert(isfield(r,'top'),'routeFeedbackLanes report lost the top counter.');
assert(r.nets==1,'Expected one right-to-left net, got %d.',r.nets);
assert(r.changed+r.reverted==1,'Expected one routing decision, got %d/%d.',r.changed,r.reverted);
assert(isequaln(sem,simunanju.layout.diagramSignature(s)),'Routing changed connections or metadata.');
assert(after.numLinesCrossingBlocks==0&&after.numNonOrthogonalSegments==0, ...
    'Routing introduced a hard defect.');
assert(after.numCrossings<=before.numCrossings, ...
    'Feedback routing added crossings: %d -> %d.',before.numCrossings,after.numCrossings);
end
