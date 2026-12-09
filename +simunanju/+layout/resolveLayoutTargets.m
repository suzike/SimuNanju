function target=resolveLayoutTargets(scope,requested,includeWithoutPorts)
% Resolve selection ON THE SOURCE. Scratch models use relative names, never live handles.
scope=getfullname(get_param(scope,'Handle'));
bs=find_system(scope,'SearchDepth',1,'LookUnderMasks','all','FollowLinks','off', ...
    'IncludeCommented','on','Type','block','Parent',scope); bs=sort(bs(:));
allNames=cellfun(@(b)b(numel(scope)+2:end),bs,'UniformOutput',false); allNames=reshape(string(allNames),[],1);
explicit=~isempty(requested); names=allNames;
if explicit
    if isnumeric(requested) && isreal(requested) && isvector(requested)
        pathStrings=arrayfun(@(h)string(getfullname(h)),requested(:));
    elseif ischar(requested) && isrow(requested) || isstring(requested) && isvector(requested) || iscellstr(requested) && isvector(requested)
        pathStrings=string(requested); pathStrings=pathStrings(:);
    else
        error('simunanju:preview:Selection','Selection 必须是本层块的相对名、完整路径或有效句柄。');
    end
    for k=1:numel(pathStrings)
        item=pathStrings(k);
        if ~ismissing(item) && startsWith(item,[scope '/']), item=extractAfter(item,strlength(scope)+1); end
        if ismissing(item) || ~any(item==allNames),error('simunanju:preview:Selection','选区中存在非本层或不存在的块。');end
        pathStrings(k)=item;
    end
    names=unique(pathStrings,'stable');
end
requestedNames=names;
if ~includeWithoutPorts
    [~,ix]=ismember(names,allNames);
    for k=numel(ix):-1:1
        ph=get_param(bs{ix(k)},'PortHandles');
        if all(structfun(@isempty,ph)),names(k)=[];end
    end
end
target=struct('explicit',explicit,'requested',requestedNames,'names',names,'all',allNames, ...
    'excluded',setdiff(requestedNames,names,'stable'),'restricted',explicit||numel(names)~=numel(allNames));
end
