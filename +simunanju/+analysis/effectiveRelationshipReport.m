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
        [down,~]=simunanju.analysis.downstreamBlocks(get_param(blocks{k},'Handle'));
        names=firstInside(down,scope,blocks{k});
        rows(end+1,:)={'In',get_param(blocks{k},'Name'),strjoin(names,', ')}; %#ok<AGROW>
    else
        [up,~]=simunanju.analysis.upstreamBlocks(get_param(blocks{k},'Handle'));
        names=firstInside(up,scope,blocks{k});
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

function names=firstInside(paths,scope,startBlock)
names=strings(0,1); skip=string(getfullname(startBlock));
for k=1:numel(paths)
    p=string(paths{k});
    if p==skip||~startsWith(p,string(scope)+"/"), continue; end
    names(end+1,1)=extractAfter(p,strlength(scope)+1); %#ok<AGROW>
end
names=unique(names,'stable');
end
