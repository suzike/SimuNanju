function test_linked_block_layout()
%TEST_LINKED_BLOCK_LAYOUT A user-library instance is an ordinary block.
%   The rule from the field: a block pulled in from another library/model is
%   laid out like any other block - it may even be resized - but the library
%   definition and everything inside the instance must not change.
%   This also covers the product requirement that 自动布局 writes the CURRENT
%   model in place, in one undo unit, and that a dirty (unsaved) diagram is
%   handled too.
assert(strcmp(version('-release'),'2023b'),'This regression targets R2023b.');
[~,tag]=fileparts(tempname); tag=tag(2:end);
libName=matlab.lang.makeValidName(['snj_liblb_' tag]);
mdl=matlab.lang.makeValidName(['snj_lbm_' tag]);
folder=tempname; mkdir(folder);
clean=onCleanup(@() cleanupAll(mdl,libName,folder)); %#ok<NASGU>

% ---- a user library: not shipped, not locked, masked ----------------------
lib=new_system(libName,'Library','ErrorIfShadowed');
fv=[libName '/ForceVal'];
add_block('built-in/SubSystem',fv,'Position',[0 0 70 70]);
add_block('built-in/Inport',[fv '/In1'],'Position',[20 30 50 44]);
add_block('built-in/Outport',[fv '/Out1'],'Position',[110 30 130 44]);
add_block('built-in/Constant',[fv '/One'],'Position',[20 70 50 90],'Value','1');
add_line(fv,'In1/1','Out1/1');   % port paths are relative to the subsystem in a library
m=Simulink.Mask.create(fv);
m.Display='text(0.5,0.5,''Force'',''horizontalAlignment'',''center'')';
libFile=fullfile(folder,[libName '.slx']);
save_system(lib,libFile);
libBytes=Simulink.getFileChecksum(libFile);
libPos=double(get_param(fv,'Position'));

% ---- a model whose linked block sits in a scramble -----------------------
new_system(mdl,'Model','ErrorIfShadowed');
add_block('built-in/Constant',[mdl '/A'],'Position',[40 300 80 340],'Value','3');
add_block('built-in/Gain',[mdl '/G'],'Position',[220 210 260 250],'Gain','2');
% Offset just enough that the canonical compact placement cannot coincide
% with the instance's original top-left by accident.
add_block([libName '/ForceVal'],[mdl '/ForceVal'],'Position',[205 205 275 285]);
add_block('built-in/Outport',[mdl '/O'],'Position',[210 205 240 219]);
add_line(mdl,'A/1','G/1'); add_line(mdl,'G/1','ForceVal/In1'); add_line(mdl,'ForceVal/Out1','O/1');
mdlFile=fullfile(folder,[mdl '.slx']);
save_system(mdl,mdlFile);
assert(strcmp(get_param([mdl '/ForceVal'],'StaticLinkStatus'),'resolved'), ...
    'Test setup: the library instance is not resolved.');

pos0=positions(mdl); pts0=points(mdl); nLines0=numel(pts0.h);
before=simunanju.metrics.layoutMetrics(mdl);
assert(before.numBlockOverlaps>=1,'Test setup: the scramble has no overlap to fix.');
fv0=double(get_param([mdl '/ForceVal'],'Position'));

% ---- 1. saved model: preview, then write the live model in place ----------
r=simunanju.previewLayout(mdl,'OutputDir',folder,'ForceReevaluate',true);
assert(r.accepted,'Preview rejected (%s).',explain(r));
ctx=simunanju.Context(mdl);
ap=simunanju.applyLayoutInPlace(r,ctx);
assert(ap.undo && ap.movedBlocks>0,'Nothing was written back: %s',ap.reason);
assert(ap.skippedNets==0 && ap.routedFallback==0,'A net was not transplanted: %s',ap.reason);
assert(ap.copiedNets>=3,'Expected all three nets to be rebuilt.');
assert(~isequal(positions(mdl),pos0),'The live model did not move.');
assert(~isequal(double(get_param([mdl '/ForceVal'],'Position')),fv0), ...
    'The library-linked block was not laid out.');
after=simunanju.metrics.layoutMetrics(mdl);
assert(after.numBlockOverlaps<before.numBlockOverlaps && after.numBlockOverlaps==0,'Overlaps remain.');
assert(after.numLinesCrossingBlocks==0 && after.numNonOrthogonalSegments==0,'New routing defects.');
assert(numel(find_system(mdl,'SearchDepth',1,'FindAll','on','Type','line'))==nLines0,'Connectivity changed.');
assert(strcmp(get_param([mdl '/ForceVal'],'StaticLinkStatus'),'resolved'),'The library link broke.');

% The library and the block's interior are untouched.
assert(strcmp(Simulink.getFileChecksum(libFile),libBytes),'The library file was modified.');
assert(isequal(double(get_param(fv,'Position')),libPos),'The library definition moved.');
assert(~isempty(find_system(fv,'SearchDepth',1,'Type','block')),'Library content disappeared.');

% ---- 2. one undo restores the exact previous geometry ---------------------
st=ctx.undoStack();
assert(st.depth()>=1 && strlength(st.peekUndoName())>0,'No undo entry was recorded.');
st.undo();
assert(isequal(positions(mdl),pos0),'Undo did not restore the block positions.');
assert(isequal(points(mdl),pts0),'Undo did not restore the line points.');
st.redo();
assert(~isequal(positions(mdl),pos0),'Redo did not re-apply the layout.');
st.undo();

% ---- 3. dirty diagram: the diagram-only copy is applied in place too ------
set_param([mdl '/A'],'Position',double(get_param([mdl '/A'],'Position'))+[0 10 0 10]);
assert(strcmp(get_param(mdl,'Dirty'),'on'));
dirtyPos=positions(mdl);
r2=simunanju.previewCurrentDiagram(mdl,'OutputDir',folder,'OpenPreview',false);
assert(strcmp(r2.kind,'diagram-only'),'Dirty layout did not use a diagram-only copy.');
assert(r2.accepted,'Diagram-only preview rejected (%s).',explain(r2));
ctx2=simunanju.Context(mdl);
ap2=simunanju.applyLayoutInPlace(r2,ctx2);
assert(ap2.movedBlocks>0 && ap2.undo,'Dirty diagram was not written back: %s',ap2.reason);
assert(~isequal(positions(mdl),dirtyPos),'The dirty diagram did not move.');
assert(simunanju.metrics.layoutMetrics(mdl).numBlockOverlaps==0,'Overlaps remain after the dirty apply.');
assert(strcmp(get_param(mdl,'Dirty'),'on'),'Writing the diagram into place must not save it.');
ctx2.undoStack().undo();
assert(isequal(positions(mdl),dirtyPos),'Undo did not restore the dirty diagram.');

% ---- 3b. subsystem scope: only that layer changes ------------------------
mdl2=matlab.lang.makeValidName(['snj_lbm2_' tag]);
new_system(mdl2,'Model','ErrorIfShadowed');
m2=onCleanup(@() closeIfLoaded(mdl2)); %#ok<NASGU>
add_block('built-in/SubSystem',[mdl2 '/S'],'Position',[100 100 300 300]);
add_block('built-in/Constant',[mdl2 '/S/A'],'Position',[40 60 80 100],'Value','4');
add_block('built-in/Gain',[mdl2 '/S/G'],'Position',[210 70 250 110],'Gain','5');
add_block([libName '/ForceVal'],[mdl2 '/S/ForceVal'],'Position',[120 55 190 115]);
add_block('built-in/Outport',[mdl2 '/S/O'],'Position',[135 65 165 79]);
add_line([mdl2 '/S'],'A/1','G/1'); add_line([mdl2 '/S'],'G/1','ForceVal/In1'); add_line([mdl2 '/S'],'ForceVal/Out1','O/1');
add_block('built-in/Gain',[mdl2 '/Outside'],'Position',[420 60 460 100],'Gain','7');
save_system(mdl2,fullfile(folder,[mdl2 '.slx']));
posS=positions([mdl2 '/S']); outside0=double(get_param([mdl2 '/Outside'],'Position'));
set_param([mdl2 '/Outside'],'Position',outside0+[0 5 0 5]);
outside0=double(get_param([mdl2 '/Outside'],'Position'));
r3=simunanju.previewCurrentDiagram([mdl2 '/S'],'OutputDir',folder,'OpenPreview',false);
assert(r3.accepted,'Subsystem-scope preview rejected (%s).',explain(r3));
ctx3=simunanju.Context([mdl2 '/S']);
ap3=simunanju.applyLayoutInPlace(r3,ctx3);
assert(ap3.movedBlocks>0 && ap3.undo,'Subsystem scope was not written: %s',ap3.reason);
assert(~isequal(positions([mdl2 '/S']),posS),'The subsystem layer did not move.');
assert(isequal(double(get_param([mdl2 '/Outside'],'Position')),outside0), ...
    'A block outside the laid-out subsystem moved.');
assert(simunanju.metrics.layoutMetrics([mdl2 '/S']).numBlockOverlaps==0,'Overlaps remain in the subsystem.');
ctx3.undoStack().undo();
assert(isequal(positions([mdl2 '/S']),posS),'Undo did not restore the subsystem layer.');
clear m2

% ---- 4. refusal paths ----------------------------------------------------
bad=r; bad.accepted=false;
mustFail(@() simunanju.applyLayoutInPlace(bad,[]),'simunanju:apply:NotAccepted');
set_param([mdl '/A'],'Position',double(get_param([mdl '/A'],'Position'))+[0 20 0 20]);
save_system(mdl,mdlFile);
mustFail(@() simunanju.applyLayoutInPlace(r,ctx),'simunanju:apply:SourceChanged');
fprintf('test_linked_block_layout: all assertions passed\n');
end

function s=explain(r)
s='no candidate';
if isfield(r,'reason') && ~isempty(r.reason), s=r.reason; end
if isfield(r,'trials')
    for k=1:numel(r.trials), s=sprintf('%s | %s: %s',s,r.trials(k).strategy,r.trials(k).reason); end
end
end

function p=positions(mdl)
bs=sort(find_system(mdl,'SearchDepth',1,'Type','block','Parent',mdl));
p=zeros(numel(bs),4);
for k=1:numel(bs), p(k,:)=double(get_param(bs{k},'Position')); end
end

function s=points(mdl)
ls=sort(find_system(mdl,'SearchDepth',1,'FindAll','on','Type','line'));
s=struct('h',ls,'p',{cellfun(@(l)double(get_param(l,'Points')),num2cell(ls),'UniformOutput',false)});
end

function mustFail(f,id)
try
    f();
catch ME
    assert(strcmp(ME.identifier,id),'Expected %s, got %s: %s',id,ME.identifier,ME.message);
    return
end
error('Expected %s, but the call succeeded.',id);
end

function closeIfLoaded(mdl)
if bdIsLoaded(mdl), close_system(mdl,0); end
end

function cleanupAll(mdl,libName,folder)
if bdIsLoaded(mdl), close_system(mdl,0); end
if bdIsLoaded(libName), close_system(libName,0); end
if isfolder(folder), rmdir(folder,'s'); end
end
