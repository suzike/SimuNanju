function n=highlightFound(items)
%HIGHLIGHTFOUND Mark blocks/lines with Simulink's find highlight (read-only).
if iscell(items)||isstring(items)||ischar(items)
    items=string(items); h=zeros(numel(items),1);
    for k=1:numel(items), h(k)=get_param(char(items(k)),'Handle'); end
else
    h=double(items(:));
end
for k=1:numel(h)
    if ishandle(h(k)), hilite_system(h(k),'find'); end
end
n=numel(h);
end
