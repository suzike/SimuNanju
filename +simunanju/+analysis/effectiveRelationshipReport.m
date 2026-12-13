function file=effectiveRelationshipReport(scope,file)
%EFFECTIVERELATIONSHIPREPORT Write a PDF of input-to-block relationships.
% For every direct Inport, list the first non-virtual blocks reached inside the
% scope; for every direct Outport, list the inside source blocks. Read-only.
arguments
    scope
    file (1,1) string
end
scope=getfullname(get_param(scope,'Handle'));
blocks=find_system(scope,'SearchDepth',1,'Type','Block');
rows=cell(0,3);
for k=1:numel(blocks)
    type=get_param(blocks{k},'BlockType');
    if ~any(strcmp(type,{'Inport','Outport'})), continue; end
    if strcmp(type,'Inport')
        names=firstInside(scope,blocks{k},true);
        rows(end+1,:)={'In',get_param(blocks{k},'Name'),strjoin(names,', ')}; %#ok<AGROW>
    else
        names=firstInside(scope,blocks{k},false);
        rows(end+1,:)={'Out',get_param(blocks{k},'Name'),strjoin(names,', ')}; %#ok<AGROW>
    end
end
import mlreportgen.dom.*
doc=Document(char(file),'pdf');
cleanup=onCleanup(@() close(doc));
append(doc,Heading1('SimuNanju · Effective Relationship'));
append(doc,Paragraph(sprintf('Model: %s',bdroot(scope))));
append(doc,Paragraph(sprintf('Scope: %s',scope)));
append(doc,Paragraph('Rows list the first inside blocks on each dependency path; virtual routing blocks are skipped.'));
if isempty(rows)
    append(doc,Paragraph('No direct Inport/Outport blocks in this scope.'));
else
    t=Table([{'Direction','Port','First inside blocks'};rows]);
    t.Style=[t.Style {Border('solid','black','1px'),ColSep('solid','black','1px'),RowSep('solid','black','1px')}];
    append(doc,t);
end
close(doc); clear cleanup;
file=string(file);
end

function names=firstInside(scope,startBlock,forward)
% Stop at the first consuming/producing block on each path, not every
% transitive dependency. Keep branches distinct until names are collected.
queue=get_param(startBlock,'Handle'); seen=[]; names=strings(0,1);
while ~isempty(queue)
    h=queue(end);queue(end)=[];
    if any(seen==h),continue;end
    seen(end+1)=h; %#ok<AGROW>
    path=getfullname(h); if ~startsWith(path,[scope '/']),continue;end
    type=get_param(h,'BlockType');
    if (forward && strcmp(type,'Goto')) || (~forward && strcmp(type,'From'))
        peers=simunanju.analysis.tagPeers(h);
        queue=[queue(:);peers(:)]; %#ok<AGROW>
        continue
    end
    if ~strcmp(path,startBlock) && ~ismember(type,{'Goto','From','Mux','Demux','BusCreator','BusSelector','SignalConversion'})
        names(end+1,1)=string(path(numel(scope)+2:end)); %#ok<AGROW>
        continue
    end
    ph=get_param(h,'PortHandles');
    if forward,pins=ph.Outport;else,pins=ph.Inport;end
    for pin=pins(:).'
        l=get_param(pin,'Line'); if l<=0,continue;end
        if forward
            targets=get_param(l,'DstPortHandle');
        else
            while get_param(l,'LineParent')>0,l=get_param(l,'LineParent');end
            targets=get_param(l,'SrcPortHandle');
        end
        for t=reshape(targets(targets>0),1,[])
            queue(end+1)=get_param(get_param(t,'Parent'),'Handle'); %#ok<AGROW>
        end
    end
end
names=unique(names,'stable');
end
