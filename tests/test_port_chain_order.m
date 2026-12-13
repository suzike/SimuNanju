function test_port_chain_order()
%TEST_PORT_CHAIN_ORDER Standalone R2023b regression. Only owned temporary models.
% Run directly (also compatible with run_regressions' feval convention).
assert(strcmp(version('-release'),'2023b'),'This regression targets R2023b.');
work = tempname; mkdir(work); lib = fresh('lib'); a = fresh('a'); b = fresh('b');
guard = onCleanup(@() cleanup({b,a,lib},work));new_system(lib,'Library','ErrorIfShadowed'); stage = [lib '/Unary'];
add_block('built-in/SubSystem',stage); add_block('built-in/Inport',[stage '/u']);
add_block('built-in/Gain',[stage '/g'],'Gain','7','Position',[75 40 120 70]);
add_block('built-in/Outport',[stage '/y'],'Position',[185 50 215 64]);
add_line(stage,'u/1','g/1'); il = add_line(stage,'g/1','y/1'); set_param(il,'Name','inside');
set_param(stage,'Mask','on','MaskInitialization','','MaskDisplay','');
save_system(lib,fullfile(work,[lib '.slx']));
[sa,ba] = bank(a,stage,0); [sb,bb] = bank(b,stage,1);
lib0 = snapshot(stage); outside = snapshot(a); inside = snapshot(getfullname(ba(2,2)));
assert(strcmp(get_param(ba(2,2),'StaticLinkStatus'),'resolved') && ~isempty(inside.rect));
set_param(a,'Dirty','off'); s0 = snapshot(sa); sem = simunanju.layout.diagramSignature(sa);
[ok,note] = simunanju.layout.portChainOrder(sa,struct('Probe',true)); assert(ok,'%s',note);
assert(strcmp(get_param(a,'Dirty'),'off') && isequaln(s0,snapshot(sa)),'Probe wrote geometry.');
before = simunanju.metrics.layoutMetrics(sa);
[ok,note] = simunanju.layout.portChainOrder(sa,struct()); assert(ok,'%s',note);
sa1 = snapshot(sa); after = simunanju.metrics.layoutMetrics(sa);
assert(~isequal(s0.rect,sa1.rect)); assertRows(ba);
assert(isequal(s0.rect(:,3:4)-s0.rect(:,1:2),sa1.rect(:,3:4)-sa1.rect(:,1:2)));
assert(isequaln(rmfield(s0,{'rect','points'}),rmfield(sa1,{'rect','points'})), ...
    'A handle, endpoint, number, label, metadata, link or orientation changed.');
assert(isequaln(sem,simunanju.layout.diagramSignature(sa)) && isequaln(outside,snapshot(a)) && ...
    isequaln(inside,snapshot(getfullname(ba(2,2)))) && isequaln(lib0,snapshot(stage)));
assert(all(defects(after)==0) && any(defects(before)>0));
% Order does not come from enumeration, creation order, names or original XY.
[ok,note] = simunanju.layout.portChainOrder(sb,struct()); assert(ok,'%s',note);
assertRows(bb); assert(isequal(cell2mat(vals(ba,'Position')),cell2mat(vals(bb,'Position'))));
for i = 1:size(ba,1)
    for c = 1:size(ba,2)-1
        assert(isequal(get_param(wire(ba(i,c)),'Points'),get_param(wire(bb(i,c)),'Points')));
    end
end
% Canonical input remains eligible, but neither probing nor a second apply writes.
set_param(a,'Dirty','off'); assert(simunanju.layout.portChainOrder(sa,struct('Probe',true)));
assert(~simunanju.layout.portChainOrder(sa,struct()) && strcmp(get_param(a,'Dirty'),'off'));
assert(isequaln(sa1,snapshot(sa)));
% Already placed blocks with one nonstraight wire: changed refers to wire geometry too.
l = wire(ba(1,1)); p = get_param(l,'Points'); u = p(1,:); v = p(end,:);
set_param(l,'Points',[u;u+[20 0];u+[20 15];v+[-20 15];v+[-20 0];v]);
p = get_param(l,'Points'); assert(any(diff(p(:,2))~=0));
[ok,note] = simunanju.layout.portChainOrder(sa,struct()); assert(ok,'%s',note);
assert(isequal(sa1.rect,snapshot(sa).rect)); assertRows(ba);
fprintf('Five paths (%d blocks / %d wires): defects %s -> %s; area %.0f -> %.0f.\n', ...
    numel(ba),numel(sa1.lines),mat2str(defects(before)),mat2str(defects(after)),before.layoutArea,after.layoutArea);
testSpacing(); testUnequalLengths();
cases = {'selection','port-order','branch','merge','unwired','orphan','cycle','implicit', ...
    'direction','commented','callback','control','masked-scope','annotation','canvas'};
for k = 1:numel(cases), testRejection(cases{k}); end
assert(~simunanju.layout.portChainOrder(lib,struct('Probe',true)) && ~simunanju.layout.portChainOrder(lib,struct()));
fprintf('test_port_chain_order: all assertions passed (%d rejection fixtures plus library).\n',numel(cases));
end

function [s,b] = bank(m,stage,variant)
new_system(m,'Model','ErrorIfShadowed'); s = [m '/Bank']; add_block('built-in/SubSystem',s);
suffix = {'zeta','alpha','theta','beta','delta'}; b = zeros(5,4);
for i = 1:5
    % Numbered order intentionally disagrees with lexical and initial vertical order.
    b(i,1) = add_block('built-in/Inport',[s '/u_' suffix{i}],'Port',num2str(i));
    b(i,4) = add_block('built-in/Outport',[s '/y_' suffix{i}],'Port',num2str(i));
end
ord = 1:5; if variant, ord = fliplr(ord); end
for i = ord
    b(i,2) = add_block(stage,[s '/First_' suffix{6-i}],'AttributesFormatString',sprintf('Stage ID: %d\nv1',i));
    b(i,3) = add_block('built-in/Gain',[s '/Second_' suffix{mod(i+2,5)+1}],'Gain',num2str(i+1));
end
for i = 1:5
    sz = [30 14;45 24+2*i;50 42-2*i;30 14];
    for c = 1:4
        xy = 30+65*[mod(3*i+2*c+variant,9),mod(2*i+3*c+3*variant,8)];
        set_param(b(i,c),'Position',[xy xy+sz(c,:)]);
    end
    for c = 1:3, l = connect(s,b(i,c),b(i,c+1));
        if c==2, set_param(l,'Name',sprintf('sig_%d',i),'Tag','owned','Description','keep wire metadata'); end
    end
    pin = get_param(b(i,3),'PortHandles'); set_param(pin.Outport,'DataLogging','on');
    ui = add_block('built-in/Inport',[m '/u' num2str(i)],'Position',[20 i*50 50 i*50+14]);
    yo = add_block('built-in/Outport',[m '/y' num2str(i)],'Position',[430 i*50 460 i*50+14]);
    ph = get_param(s,'PortHandles'); up = get_param(ui,'PortHandles'); yp = get_param(yo,'PortHandles');
    add_line(m,up.Outport,ph.Inport(i)); add_line(m,ph.Outport(i),yp.Inport);
end
end

function [s,b] = small(m)
new_system(m,'Model','ErrorIfShadowed'); s = [m '/Bank']; add_block('built-in/SubSystem',s); b = zeros(2,3);
names = {repmat('W',1,36),'short'};
for i = 1:2
    b(i,1) = add_block('built-in/Inport',[s '/in' num2str(i)],'Port',num2str(i));
    b(i,2) = add_block('built-in/Gain',[s '/' names{i}]);
    b(i,3) = add_block('built-in/Outport',[s '/out' num2str(i)],'Port',num2str(i));
    sz = [30 14;40 30;30 14];
    for c = 1:3, xy = [80*c 60*(3-i)+30*mod(i+c,2)]; set_param(b(i,c),'ShowName','off','Position',[xy xy+sz(c,:)]); end
    connect(s,b(i,1),b(i,2)); connect(s,b(i,2),b(i,3));
end
end

function testSpacing()
m = fresh('text'); guard = onCleanup(@()cleanup({m},''));[s,b] = small(m); normal = struct('HGap',70,'VGap',40); tight = struct('HGap',20,'VGap',10);
[ok,note] = simunanju.layout.portChainOrder(s,normal); assert(ok,'%s',note); bare = edges(b);
assert(all(bare >= [70 70 40]) && all(bare <= [74 74 44]),'Hidden name consumed a visible-text allowance.');
% Both sides of this wide name need room. Six literal rows below are taller
% than VGap. Once text dominates, increasing body gaps must not add them again.
set_param(b(1,2),'ShowName','on','FontSize','14','AttributesFormatString',sprintf('one\ntwo\nthree\nfour\nfive\nsix'));
simunanju.layout.portChainOrder(s,tight); visible = edges(b);
simunanju.layout.portChainOrder(s,normal); assert(isequal(visible,edges(b)));
assert(all(visible>bare+[120 120 40]),'Visible text did not reserve space.');
% A single explicit signal label widens its actual channel, not all columns.
set_param(b(1,2),'ShowName','off','AttributesFormatString','');
l = wire(b(2,1)); set_param(l,'Name',repmat('W',1,45),'FontSize','14');
simunanju.layout.portChainOrder(s,normal); named = edges(b);
assert(named(1)>bare(1)+300 && named(2)==bare(2));
simunanju.layout.portChainOrder(s,tight); tightNamed = edges(b); assert(named(1)==tightNamed(1));
assertRows(b);
fprintf('Spacing [left gap right gap row gap]: hidden %s, visible %s, named wire %s.\n', ...
    mat2str(bare),mat2str(visible),mat2str(named));
end
function g = edges(b)
p = cell2mat(vals(b(1,:),'Position')); q = get_param(b(2,2),'Position');
g = [p(2,1)-p(1,3),p(3,1)-p(2,3),q(2)-p(2,4)];
end
function testUnequalLengths()
m = fresh('short'); guard = onCleanup(@()cleanup({m},''));[s,b] = small(m); delete_line(wire(b(1,1))); delete_line(wire(b(1,2))); delete_block(b(1,2));
connect(s,b(1,1),b(1,3)); [ok,note] = simunanju.layout.portChainOrder(s,struct()); assert(ok,'%s',note);
out = cell2mat(vals(b(:,3),'Position')); assert(out(1,1)==out(2,1) && out(1,2)<out(2,2));
assert(all(defects(simunanju.metrics.layoutMetrics(s))==0));
end

function testRejection(kind)
m = fresh('no'); guard = onCleanup(@()cleanup({m},''));[s,b] = small(m); o = struct();
switch kind
    case 'selection', o.Selection = getfullname(b(1,2));
    case 'port-order', set_param(b(2,3),'Port','1');
    case 'branch'
        delete_line(wire(b(2,2))); connect(s,b(1,2),b(2,3)); assert(numel(get_param(wire(b(1,2)),'DstPortHandle'))==2);
    case 'merge'
        delete_line(wire(b(1,2))); delete_line(wire(b(2,2)));
        u = add_block('built-in/Sum',[s '/merge'],'Inputs','++'); p = get_param(u,'PortHandles');
        for i=1:2, a = get_param(b(i,2),'PortHandles'); add_line(s,a.Outport,p.Inport(i)); connect(s,u,b(i,3)); end
    case 'unwired', delete_line(wire(b(2,2)));
    case 'orphan', add_line(s,[420 400;465 400]);
    case 'cycle'
        a = add_block('built-in/Gain',[s '/x'],'Position',[320 300 360 330]);
        c = add_block('built-in/Gain',[s '/y'],'Position',[430 330 470 360]); connect(s,a,c); connect(s,c,a);
    case 'implicit'
        delete_line(wire(b(1,1))); a = add_block('built-in/Goto',[s '/send'],'GotoTag','route');
        c = add_block('built-in/From',[s '/recv'],'GotoTag','route'); connect(s,b(1,1),a); connect(s,c,b(1,2));
    case 'direction', set_param(b(2,2),'Orientation','left');
    case 'commented', set_param(b(1,2),'Commented','on');
    case 'callback', set_param(b(2,2),'MoveFcn','error(''MoveFcn must not run'')');
    case 'control'
        delete_line(wire(b(2,1))); delete_line(wire(b(2,2))); delete_block(b(2,2));
        sub = [s '/controlled']; u = add_block('built-in/SubSystem',sub);
        add_block('built-in/Inport',[sub '/in']); add_block('built-in/Outport',[sub '/out']);
        add_block('built-in/EnablePort',[sub '/enable']); add_line(sub,'in/1','out/1');
        connect(s,b(2,1),u); connect(s,u,b(2,3));
    case 'masked-scope', set_param(s,'Mask','on');
    case 'annotation', Simulink.Annotation(s,'A fixed note');
    case 'canvas', o.HGap = 40000;
end
set_param(m,'Dirty','off'); before = snapshot(s); probe = o; probe.Probe = true;
[ok,why] = simunanju.layout.portChainOrder(s,probe); assert(~ok && ~isempty(why),'Unexpected Probe success: %s',kind);
[ok,why] = simunanju.layout.portChainOrder(s,o); assert(~ok && ~isempty(why),'Unexpected apply success: %s',kind);
assert(strcmp(get_param(m,'Dirty'),'off') && isequaln(before,snapshot(s)),'Rejected %s wrote geometry.',kind);
end

function s = snapshot(scope)
args = {'SearchDepth',1,'FindAll','on','LookUnderMasks','all','FollowLinks','on','IncludeCommented','on'};
b = find_system(scope,args{:},'Type','block','Parent',scope); b = sort(b(:));
l = find_system(scope,args{:},'Type','line'); l = sort(l(:));
s.blocks = b; s.rect = cell2mat(vals(b,'Position')); s.names = vals(b,'Name');
s.orient = vals(b,'Orientation'); s.links = vals(b,'StaticLinkStatus'); s.ref = vals(b,'ReferenceBlock');
s.pins = vals(b,'PortHandles'); t = vals(b,'BlockType'); s.number = vals(b(ismember(t,{'Inport','Outport'})),'Port');
s.lines = l; s.src = vals(l,'SrcPortHandle'); s.dst = vals(l,'DstPortHandle');
s.children = vals(l,'LineChildren'); s.parent = vals(l,'LineParent'); s.points = vals(l,'Points');
s.label = vals(l,'Name'); s.tag = vals(l,'Tag'); s.description = vals(l,'Description');
end
function assertRows(b)
prev = -inf;
for i = 1:size(b,1)
    expected = []; p = cell2mat(vals(b(i,:),'Position')); assert(all(p(2:end,1)>p(1:end-1,3)));
    for c = 1:size(b,2)
        ph = get_param(b(i,c),'PortHandles'); xy = cell2mat(vals([ph.Inport ph.Outport],'Position'));
        if isempty(expected), expected = xy(1,2); end
        assert(all(xy(:,2)==expected),'Pins on a path do not share a row.');
        if c<size(b,2)
            pts = get_param(wire(b(i,c)),'Points'); assert(all(pts(:,2)==expected) && all(diff(pts(:,1))>=0));
        end
    end
    assert(expected>prev); prev = expected;
end
for c = 1:size(b,2), p = cell2mat(vals(b(:,c),'Position')); assert(numel(unique(p(:,1)))==1); end
end
function d = defects(q)
d = [q.numBlockOverlaps q.numLinesCrossingBlocks q.numNonOrthogonalSegments q.numCrossings q.numBends ...
    q.portBlockChecks.numIncorrectX q.portBlockChecks.numIncorrectYOrder];
end
function l = connect(s,source,dest)
a = get_param(source,'PortHandles'); b = get_param(dest,'PortHandles'); l = add_line(s,a.Outport,b.Inport,'autorouting','on');
end
function l = wire(source)
p = get_param(source,'PortHandles'); l = get_param(p.Outport,'Line');
end
function v = vals(h,key)
v = cell(0,1); if isempty(h), return; end
v = get_param(h(:),key); if ~iscell(v), v = {v}; end; v = v(:);
end
function m = fresh(prefix)
[~,id] = fileparts(tempname); m = ['snj_chain_' prefix '_' id(end-11:end)];
end
function cleanup(models,dir)
for k = 1:numel(models), if bdIsLoaded(models{k}), close_system(models{k},0); end; end
if ~isempty(dir) && isfolder(dir), rmdir(dir,'s'); end
end
