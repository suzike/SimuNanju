function n=clearHighlights(scope)
%CLEARHIGHLIGHTS Remove only the 'find' highlights in this model.
root=bdroot(getfullname(get_param(scope,'Handle')));
blocks=find_system(root,'FindAll','on','Type','block','HiliteAncestors','find');
lines=find_system(root,'FindAll','on','Type','line','HiliteAncestors','find');
n=0;
for k=1:numel(blocks), hilite_system(blocks(k),'none'); n=n+1; end
for k=1:numel(lines), hilite_system(lines(k),'none'); n=n+1; end
end
