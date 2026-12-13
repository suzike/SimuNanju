function test_comment_follow()
%TEST_COMMENT_FOLLOW A comment moves with the block it describes, a title does not.
% Reference: comment boxes stay above their targets after a layout. A comment
% above one block must move by that block's exact delta; a full-width title
% above several blocks is ambiguous and must stay put; a partial layout must not
% touch comments at all. Areas already carry their own members.
assert(strcmp(version('-release'),'2023b'),'This regression targets R2023b.');
work=tempname; [ok,msg,id]=mkdir(work); assert(ok&&isempty(id),'%s',msg);
cleanWork=onCleanup(@() rmdir(work,'s')); %#ok<NASGU>
[~,uid]=fileparts(tempname); mdl=matlab.lang.makeValidName(['snj_cmt_' uid(end-11:end)]);
f=fullfile(work,[mdl '.slx']); build(mdl,f);
h=load_system(f); clean=onCleanup(@() closeOwned(h)); %#ok<NASGU>
s=[mdl '/L'];
c1=find_system(s,'FindAll','on','Type','annotation');
% Two text boxes exist: one over B, one title spanning the row. Tell them apart
% by their text, not by handle order.
% Annotation text survives save/reload; the box size may be recomputed, so
% identify by text (char(), because Text can come back as a string).
note=0; title=0; c1pos=zeros(0,4); tpos=zeros(0,4);
for k=reshape(c1,1,[])
    a=get_param(k,'Object'); q=double(a.Position(:).');
    txt=strtrim(char(a.Text));
    if strcmp(txt,'about B'), note=k; c1pos=q;
    elseif strcmp(txt,'TITLE'), title=k; tpos=q;
    end
end
assert(note>0&&title>0,'Fixture annotations missing.');
st=simunanju.layout.followAnnotations(s);
assert(numel(st.comments)==1&&isequal(st.comments(1).h,note), ...
    'Exactly the anchored comment must be captured, got %d.',numel(st.comments));
assert(~isequal(st.comments(1).h,title),'The ambiguous title must not be captured.');
% A partial layout must not move any comment.
stR=simunanju.layout.followAnnotations(s,[],false);
assert(isempty(stR.comments),'A restricted layout must not claim comments.');
% Move each block by its own delta, then apply.
mv=struct('A',[0 120],'B',[320 40],'C',[0 300]);
names=fieldnames(mv);
for k=1:numel(names)
    p=get_param([s '/' names{k}],'Position');
    d=mv.(names{k}); set_param([s '/' names{k}],'Position',[p(1:2)+d, p(3:4)+d]);
end
simunanju.layout.followAnnotations(s,st);
a=get_param(note,'Object'); q=double(a.Position(:).');
d=mv.B;
assert(isequal(q(1:2),c1pos(1:2)+d),'The comment did not move with block B: %s vs %s.', ...
    mat2str(q(1:2)),mat2str(c1pos(1:2)+d));
% Simulink refits an annotation box to its text, so only the origin is a contract.
assert(q(3)>0&&q(4)>0,'The comment lost its box.');
b=double(get_param([s '/B'],'Position'));
assert(q(2)<b(2),'The comment is no longer above B.');
t=get_param(title,'Object'); tp=double(t.Position(:).');
assert(isequal(tp,tpos),'The full-width title moved.');
fprintf('PASS comment follow: note moved with B by %s, title fixed, restricted capture empty.\n',mat2str(d));
end

function build(mdl,file)
h=new_system(mdl,'Model','ErrorIfShadowed'); clean=onCleanup(@() closeOwned(h)); %#ok<NASGU>
s=[mdl '/L']; add_block('built-in/SubSystem',s);
add_block('built-in/Gain',[s '/A'],'Position',[20 200 100 240]);
add_block('built-in/Gain',[s '/B'],'Position',[200 200 280 240]);
add_block('built-in/Gain',[s '/C'],'Position',[400 200 480 240]);
% Directly above B (20 px gap, full overlap).
a=Simulink.Annotation(s,'about B'); a.Position=[200 150 80 30];
% A caption with no block under it: nothing to follow, so it must stay put.
t=Simulink.Annotation(s,'TITLE'); t.Position=[700 100 120 30];
save_system(h,file);
end

function closeOwned(h)
try
    close_system(get_param(h,'Name'),0);
catch
end
end
