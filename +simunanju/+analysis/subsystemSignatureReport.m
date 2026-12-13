function file=subsystemSignatureReport(scope,file)
%SUBSYSTEMSIGNATUREREPORT Write a PDF listing the subsystem's interface signals.
% Read-only. Each direct Inport/Outport block is one row: direction, port
% name, stored signal label on its connecting line, and the inside peer block.
arguments
    scope
    file (1,1) string
end
scope=getfullname(get_param(scope,'Handle'));
rows=interfaceRows(scope);
import mlreportgen.dom.*
doc=Document(char(file),'pdf');
cleanup=onCleanup(@() close(doc));
append(doc,Heading1('SimuNanju · Subsystem Signature'));
append(doc,Paragraph(sprintf('Model: %s',bdroot(scope))));
append(doc,Paragraph(sprintf('Scope: %s',scope)));
append(doc,Paragraph(sprintf('Generated: %s',char(datetime('now','Format','yyyy-MM-dd HH:mm:ss')))));
if isempty(rows)
    append(doc,Paragraph('No direct Inport/Outport blocks in this scope.'));
else
    data=[{'Direction','Port','Signal label','Inside peer'};rows];
    t=Table(data);
    t.Style=[t.Style {Border('solid','black','1px'),ColSep('solid','black','1px'),RowSep('solid','black','1px')}];
    append(doc,t);
end
close(doc); clear cleanup;
file=string(file);
end

function rows=interfaceRows(scope)
blocks=find_system(scope,'SearchDepth',1,'Type','Block');
rows=cell(0,4);
for k=1:numel(blocks)
    type=get_param(blocks{k},'BlockType');
    if ~any(strcmp(type,{'Inport','Outport'})), continue; end
    ph=get_param(blocks{k},'PortHandles');
    if strcmp(type,'Inport')
        p=ph.Outport(1); dir='In';
    else
        p=ph.Inport(1); dir='Out';
    end
    l=get_param(p,'Line');
    if l>0
        if strcmp(type,'Inport'), peerPort=get_param(l,'DstPortHandle');
        else, peerPort=get_param(l,'SrcPortHandle'); end
    else
        peerPort=-1;
    end
    label="";
    if get_param(p,'Line')>0
        root=get_param(p,'Line'); while get_param(root,'LineParent')~=-1, root=get_param(root,'LineParent'); end
        label=string(get_param(root,'Name'));
    end
    peers=strings(0,1);
    for pin=reshape(peerPort(peerPort>0),1,[])
        pb=get_param(pin,'Parent');
        if startsWith(pb,[scope '/']), peers(end+1,1)=string(pb(numel(scope)+2:end));end %#ok<AGROW>
    end
    peer=strjoin(unique(peers,'stable'),', ');
    rows(end+1,:)={dir,get_param(blocks{k},'Name'),char(label),char(peer)}; %#ok<AGROW>
end
end
