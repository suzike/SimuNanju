function test_feedback_lanes()
%TEST_FEEDBACK_LANES Return segments get a lane below the row, nothing else moves.
% Two topologies from the reference feedback experiment:
%   pure loop  - Delay feeds only the summing junction (all destinations left)
%   loop + out - the same Delay also feeds an Outport, so only the return child
%                of that net may move; the forward part of the same net must stay.
% Also checks that a forward-only graph is left alone.
assert(strcmp(version('-release'),'2023b'),'This regression targets R2023b.');
work=tempname; [ok,msg,id]=mkdir(work); assert(ok&&isempty(id),'%s',msg);
cleanWork=onCleanup(@() rmdir(work,'s')); %#ok<NASGU>
[~,id]=fileparts(tempname); tag=id(end-11:end);

% --- pure feedback -------------------------------------------------------
mdl1=matlab.lang.makeValidName(['snj_fbp_' tag]); f1=fullfile(work,[mdl1 '.slx']);
buildLoop(mdl1,f1,false); h1=load_system(f1); c1=onCleanup(@() closeOwned(h1)); %#ok<NASGU>
s1=[mdl1 '/Loop']; [sem1,~]=simunanju.layout.diagramSignature(s1);
fwd1=forwardPoints(s1,{'in','sum','gain'}); fb1=delayLine(s1);
before1=simunanju.metrics.layoutMetrics(s1);
r1=simunanju.layout.routeFeedbackLeaves(s1);
assert(r1.nets==1&&r1.changed==1&&r1.reverted==0,'Pure loop: expected 1/1/0, got %d/%d/%d.', ...
    r1.nets,r1.changed,r1.reverted);
assert(isequaln(sem1,simunanju.layout.diagramSignature(s1)),'Pure loop: routing changed connections or metadata.');
assert(isequal(fwd1,forwardPoints(s1,{'in','sum','gain'})),'Pure loop: a forward net was redrawn.');
p1=double(get_param(fb1,'Points')); low1=max(blockBottom(s1));
assert(max(p1(:,2))>low1,'Pure loop: the lane is not below the block row.');
assert(orthogonal(p1),'Pure loop: the lane is not orthogonal.');
after1=simunanju.metrics.layoutMetrics(s1);
assert(after1.numLinesCrossingBlocks==0&&after1.numNonOrthogonalSegments==0);
assert(after1.numCrossings<=before1.numCrossings,'Pure loop added crossings: %d -> %d.', ...
    before1.numCrossings,after1.numCrossings);

% --- loop that also drives an Outport ------------------------------------
mdl2=matlab.lang.makeValidName(['snj_fbm_' tag]); f2=fullfile(work,[mdl2 '.slx']);
buildLoop(mdl2,f2,true); h2=load_system(f2); c2=onCleanup(@() closeOwned(h2)); %#ok<NASGU>
s2=[mdl2 '/Loop']; [sem2,~]=simunanju.layout.diagramSignature(s2);
root2=delayLine(s2); rootPts2=double(get_param(root2,'Points'));
fb2=returnLeaf(s2); assert(fb2>0&&fb2~=root2,'The mixed fixture has no return child.');
before2=simunanju.metrics.layoutMetrics(s2);
r2=simunanju.layout.routeFeedbackLeaves(s2);
assert(r2.nets==1&&r2.changed==1&&r2.reverted==0,'Loop+out: expected 1/1/0, got %d/%d/%d.', ...
    r2.nets,r2.changed,r2.reverted);
assert(isequaln(sem2,simunanju.layout.diagramSignature(s2)),'Loop+out: routing changed connections or metadata.');
assert(isequal(rootPts2,double(get_param(root2,'Points'))),'Loop+out: the forward part of the net was redrawn.');
p2=double(get_param(fb2,'Points')); low2=max(blockBottom(s2));
assert(max(p2(:,2))>low2,'Loop+out: the return lane is not below the block row.');
assert(orthogonal(p2),'Loop+out: the return lane is not orthogonal.');
after2=simunanju.metrics.layoutMetrics(s2);
assert(after2.numLinesCrossingBlocks==0&&after2.numNonOrthogonalSegments==0);
assert(after2.numCrossings<=before2.numCrossings,'Loop+out added crossings: %d -> %d.', ...
    before2.numCrossings,after2.numCrossings);

% --- forward-only graph is untouched ------------------------------------
mdl3=matlab.lang.makeValidName(['snj_fbf_' tag]); h3=new_system(mdl3,'Model','ErrorIfShadowed');
c3=onCleanup(@() closeOwned(h3)); %#ok<NASGU>
s3=[mdl3 '/Chain']; add_block('built-in/SubSystem',s3);
add_block('built-in/Inport',[s3 '/in'],'Position',[20 100 50 114]);
add_block('built-in/Gain',[s3 '/g'],'Position',[120 95 160 125]);
add_block('built-in/Outport',[s3 '/out'],'Position',[240 100 270 114]);
add_line(s3,'in/1','g/1','autorouting','on'); add_line(s3,'g/1','out/1','autorouting','on');
q=simunanju.layout.routeFeedbackLeaves(s3);
assert(q.nets==0&&q.changed==0,'A forward chain must not be treated as feedback.');
fprintf('PASS feedback lanes: pure %d px, loop+out %d px below the row; forward nets untouched; crossings %d->%d and %d->%d.\n', ...
    round(max(p1(:,2))-low1),round(max(p2(:,2))-low2),before1.numCrossings,after1.numCrossings, ...
    before2.numCrossings,after2.numCrossings);
end

function buildLoop(mdl,file,withOut)
h=new_system(mdl,'Model','ErrorIfShadowed'); clean=onCleanup(@() closeOwned(h)); %#ok<NASGU>
s=[mdl '/Loop']; add_block('built-in/SubSystem',s);
add_block('built-in/Inport',[s '/in'],'Position',[20 100 50 114]);
add_block('built-in/Sum',[s '/sum'],'Inputs','++','Position',[120 95 150 125]);
add_block('built-in/Gain',[s '/gain'],'Position',[220 95 260 125]);
add_block('built-in/UnitDelay',[s '/delay'],'Position',[330 95 370 125]);
add_line(s,'in/1','sum/1','autorouting','on');
add_line(s,'sum/1','gain/1','autorouting','on');
add_line(s,'gain/1','delay/1','autorouting','on');
if withOut
    add_block('built-in/Outport',[s '/out'],'Position',[450 100 480 114]);
    add_line(s,'delay/1','out/1','autorouting','on');   % the net's forward part
end
% The return edge is drawn through the middle first, as a user would leave it.
l=add_line(s,'delay/1','sum/2','autorouting','on');
p=double(get_param(l,'Points'));
set_param(l,'Points',[p(1,:); p(1,1)+20 p(1,2); p(1,1)+20 60; 100 60; 100 p(end,2); p(end,:)]);
save_system(h,file);
end

function l=delayLine(s)
ph=get_param([s '/delay'],'PortHandles'); l=get_param(ph.Outport,'Line');
end

function l=returnLeaf(s)
% The child of the delay net that ends on the summing junction.
root=delayLine(s); ch=get_param(root,'LineChildren'); ch=ch(ch>0); l=0;
for k=reshape(ch,1,[])
    dp=get_param(k,'DstPortHandle');
    if isscalar(dp)&&dp>0&&strcmp(get_param(get_param(dp,'Parent'),'Name'),'sum'), l=k; return; end
end
end

function pts=forwardPoints(s,names)
pts=cell(1,numel(names));
for k=1:numel(names)
    ph=get_param([s '/' names{k}],'PortHandles');
    l=get_param(ph.Outport,'Line');
    if l>0, pts{k}=double(get_param(l,'Points')); else, pts{k}=[]; end
end
end

function r=blockBottom(s)
b=find_system(s,'SearchDepth',1,'Type','block','Parent',s);
p=get_param(b,'Position'); if ~iscell(p), p={p}; end
r=cellfun(@(v) v(4),p,'UniformOutput',true);
end

function tf=orthogonal(p)
tf=all(abs(diff(p(:,1)))<1e-9|abs(diff(p(:,2)))<1e-9);
end

function closeOwned(h)
% Discard without saving: the name form is the documented "close, do not save".
try
    % A Simulink model handle is not an HG handle, so do not gate on ishghandle:
    % ask the model for its name and close that name only (never bdclose('all')).
    try
        close_system(get_param(h,'Name'),0);
    catch
    end
catch
end
end
