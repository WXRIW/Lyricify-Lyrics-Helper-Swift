#!/usr/bin/env python3
"""Create self-authored parser edge inputs, never reference outputs."""
from pathlib import Path
import base64
import json
root = Path(__file__).resolve().parents[2] / 'LyricifyLyricsHelperTests/Fixtures/TextEdges'
(root / 'Inputs').mkdir(parents=True, exist_ok=True)
cases = []
def add(name, kind, text, **kwargs):
    (root / 'Inputs' / (name + '.txt')).write_bytes(text.encode('utf-8'))
    cases.append(dict(id=name, rawType=kind, input='Inputs/' + name + '.txt', **kwargs))
def js(value): return json.dumps(value, ensure_ascii=False, separators=(',', ':'))
lrc = {
'inline-time': '[00:01]North [00:02]Star',
'leading-noise': 'ignored [00:01]North\ntext [00:02]Star',
'adjacent-tag': '[00:01][note]North',
'adjacent-attribute': '[00:01][ar:A]North',
'spaced-tag': '[00:01] [00:02]North',
'duplicate-tags': '[00:02][00:01][00:01]North\n[00:01]Star',
'empty-eof': '[00:01]',
'empty-newline': '[00:01]\n',
'empty-before-next': '[00:01]\n[00:02]Star',
'empty-two-newlines': '[00:01]\n\n',
'one-char-eof': '[00:01]A',
'literal-bracket-eof': '[00:01][x]',
'open-bracket-eof': '[00:01][',
'attribute-adjacent': '[ar:A][ti:North][length: 42 ][length:bad][offset: 5 ]\n[00:01]Star',
'attribute-multiline': '[ar:A\nB]\n[00:01]North',
'attribute-after-body': '[00:01]North[ar:A]\n[00:02]Star',
'malformed-attribute': '[notclosed\n[ar:A]\n[00:01]North',
'offset-letters': '[offset:x]\n[00:01]North',
'offset-blank': '[offset:]\n[00:01]North',
'offset-inline': '[offset:20][00:01]North',
'minutes-only': '[12]North',
'dot-separators': '[1.02.3]North\n[1.02]Star',
'fraction-empty': '[00:01.]North',
'fraction-long': '[00:01.1234]North',
'fraction-letters': '[00:01.ab]North',
'seconds-letter': '[00:x]North',
'negative-time': '[-1:02]North\n[00:03]Star',
'overflow-time': '[999999999999:01]North',
'cr-only': '[00:01]North\r[00:02]Star\r',
'crlf-double': '[00:01]North\r\n\r\n[00:02]Star\r\n',
'whitespace': '  [00:01] \tNorth\u00a0 \n[00:02]\u0085Star\u200b',
'embedded-control': '[00:01]North\x00Star\n[00:02]East\u2028Field',
}
for name, text in lrc.items(): add('lrc-' + name, 'Lrc', text)
for kind, prefix in [('LyricifyLines','lyl'), ('Qrc','qrc'), ('LyricifySyllable','lys')]:
    body = '[1000,2000]North' if prefix == 'lyl' else '[4]North(1000,500) Star(1500,500)'
    for name, text in {
        'headers': '[ar:A]\n[ar:B]\n[length: 42 ]\n[length:bad]\n[offset: +10 ]\n' + body,
        'headers-inline': '[ar:A][ti:North]\n' + body,
        'blank-header-gap': '[ar:A]\n\n[ti:North]\n' + body,
        'cr-only': '[ar:A]\r' + body + '\r' + body,
        'crlf': '[ar:A]\r\n' + body + '\r\n' + body + '\r\n',
        'empty': '',
        'spaces': '  \t ',
        'trailing': body + '\n\n',
    }.items(): add(prefix + '-' + name, kind, text)
for name,text in {
    'signed-fields':'[ +1000 , 2000 ] North \n[-10,-1] Star',
    'midline-close':'[1000,2000]North]Star',
    'extra-comma':'[1000,2000,3000]North\n[1000,2000]Star',
    'offset-overflow':'[offset:-1]\n[2147483647,2147483647]North',
}.items(): add('lyl-' + name,'LyricifyLines',text)
for name,text in {
    'zero-matches':'[0,0]North',
    'negative-syllable':'[0,0]North(-10,20) Star(10,20)',
    'trailing-text':'[0,0]North(1000,100) trailing',
    'middle-newline':'[0,0]North(1000,100)\ntext only\n[0,0]Star(2000,100)',
    'line-overflow':'[0,0]North(2147483647,100)',
    'offset-overflow':'[offset:10]\n[0,0]North(1,100)',
}.items(): add('qrc-' + name,'Qrc',text)
for name,text in {
    'explicit-bg':'[4]North(1000,100)\n[6](Star)(1100,100)',
    'implicit-bg-eof':'[0]North(1000,100)\n[0](Star)(1100,100)',
    'implicit-bg-middle':'[0]North(1000,100)\n[0](Star)(1100,100)\n[0]East(1200,100)',
    'signed-property':'[-1]North(1000,100)\n[+4]Star(1100,100)',
}.items(): add('lys-' + name,'LyricifySyllable',text)
kbody='[1000,1000]<0,500,0>North<500,500,0> Star'
trans = base64.b64encode(js({'content':[{'type':1,'lyricContent':[['//'],['星']]}]}).encode()).decode()
for name,text in {
    'metadata':'[hash:h]\n[ar:A]\n[offset: 10 ]\n'+kbody,
    'invalid-language':'[language:not-base64]\n'+kbody,
    'empty-language':'[language:]\n'+kbody,
    'translation-placeholder':'[language:'+trans+']\n'+kbody+'\n'+kbody,
    'garbage-leading':'garbage\n  '+kbody+'\n'+kbody,
    'cr-only':kbody+'\r'+kbody,
    'signed-fields':'[ 1000 , 1000 ]< 0 , 500 ,0>North',
    'other-third':'[1000,1000]<0,500,1>North',
    'literal-angle':'[1000,1000]<0,500,0>North <name> Star',
    'trailing-angle':'[1000,1000]<0,500,0>North<500,500',
    'empty-text':'[1000,1000]<0,500,0>',
    'no-tags':'[1000,1000]North',
    'overflow':'[2147483647,1000]<0,500,0>North',
    'empty':'',
}.items(): add('krc-' + name,'Krc',text)
ybody='[1000,1000](1000,500,0)North(1500,500,0) Star'
credit=lambda t,tx:js({'t':t,'c':[{'tx':tx}]})
for name,text in {
    'trailing-space':ybody+' ',
    'empty':'',
    'blank':'\n\r\n',
    'only-credit':credit(0,'North'),
    'only-credit-newline':credit(0,'North')+'\n',
    'both-credits':credit(0,'Heading')+'\n'+ybody+'\n'+credit(3000,'End'),
    'leading-spaces':'  '+credit(0,'Heading')+'\n'+ybody,
    'credit-null':js({'t':0,'c':None})+'\n'+ybody,
    'credit-missing':js({'t':0})+'\n'+ybody,
    'credit-number-string':js({'t':'12','c':[{'tx':123,'li':'image','or':'uri'}]})+'\n'+ybody,
    'writers-order':js({'t':0,'c':[{'tx':'作词：'},{'tx':'A'},{'tx':'/'},{'tx':'B'}]})+'\n'+ybody+'\n'+js({'t':3000,'c':[{'tx':'作词：'},{'tx':'Z'}]}),
    'cr-only':ybody+'\r'+ybody+'\r',
    'blank-between':ybody+'\n\n\n'+ybody,
    'literal-parentheses':'[0,1000](0,1000,0)North (aside) end',
    'literal-brackets':'[0,1000](0,1000,0)North [aside] end',
    'literal-comma':'[0,1000](0,1000,0)North, Star',
    'comma-number':'[0,1000](0,1000,0)North,2Star',
    'negative-syllable':'[0,1000](-10,20,0)North(10,20,0)Star',
    'unknown-third':'[0,1000](0,500,abc)North',
    'missing-final-text':'[0,1000](0,1000,0)',
    'untimed-row':'not timed\n'+ybody,
    'overflow':'[0,1000](2147483647,1000,0)North',
}.items(): add('yrc-' + name,'Yrc',text,bodyOnly=name not in ['only-credit','only-credit-newline','both-credits','leading-spaces','credit-null','credit-missing','credit-number-string','writers-order'])
def spotify(lyrics): return js({'lyrics':lyrics})
for name,value in {
    'missing-lines':{'syncType':'LINE_SYNCED'},
    'null-lines':{'syncType':'LINE_SYNCED','lines':None},
    'null-row':{'syncType':'LINE_SYNCED','lines':[None]},
    'missing-words':{'syncType':'LINE_SYNCED','lines':[{'startTimeMs':'1'}]},
    'null-words':{'syncType':'LINE_SYNCED','lines':[{'startTimeMs':'1','words':None}]},
    'numeric-strings':{'syncType':'LINE_SYNCED','lines':[{'startTimeMs':12,'endTimeMs':20,'words':123}]},
    'whitespace-time':{'syncType':'LINE_SYNCED','lines':[{'startTimeMs':' +12 ','endTimeMs':' 20 ','words':'North'}]},
    'bool-words':{'syncType':'LINE_SYNCED','lines':[{'startTimeMs':'1','words':True}]},
    'unknown-sync':{'syncType':'OTHER','lines':[{'startTimeMs':'1','words':'North'}]},
    'syllable-remainder':{'syncType':'SYLLABLE_SYNCED','lines':[{'words':'North','syllables':[{'startTimeMs':'1','endTimeMs':'2','numChars':'2'}]}]},
    'syllable-negative':{'syncType':'SYLLABLE_SYNCED','lines':[{'words':'North','syllables':[{'numChars':'-1'}]}]},
    'syllable-whitespace':{'syncType':'SYLLABLE_SYNCED','lines':[{'words':'North','syllables':[{'startTimeMs':' +1 ','endTimeMs':' 2 ','numChars':' 2 '}]}]},
    'null-syllable':{'syncType':'SYLLABLE_SYNCED','lines':[{'words':'North','syllables':[None]}]},
    'case-insensitive':{'SYNCTYPE':'UNSYNCED','LINES':[{'WORDS':'North'}]},
}.items(): add('spotify-'+name,'Spotify',spotify(value))
for name,text in {'null':'null','empty':'','array':'[]','trailing-comma':'{"lyrics":{"syncType":"UNSYNCED","lines":[{"words":"North",}],}}','comment':'{/*comment*/"lyrics":{"syncType":"UNSYNCED","lines":[{"words":"North"}]}}','single-quotes':"{'lyrics':{'syncType':'UNSYNCED','lines':[{'words':'North'}]}}"}.items(): add('spotify-'+name,'Spotify',text)
def musix(calls): return js({'message':{'body':{'macro_calls':calls}}})
def call(body,status=200): return {'message':{'header':{'status_code':status},'body':body}}
plain={'track.lyrics.get':call({'lyrics':{'lyrics_body':'  North\r\n Star  '}})}
for name,calls in {
    'plain':plain,
    'status-string':{'track.lyrics.get':call({'lyrics':{'lyrics_body':'North'}},'200')},
    'status-float':{'track.lyrics.get':call({'lyrics':{'lyrics_body':'North'}},200.0)},
    'status-bool':{'track.lyrics.get':call({'lyrics':{'lyrics_body':'North'}},True)},
    'body-number':{'track.lyrics.get':call({'lyrics':{'lyrics_body':123}})},
    'body-space':{'track.lyrics.get':call({'lyrics':{'lyrics_body':' '}})},
    'rich-null-fallback':{'track.richsync.get':call({'richsync':{'richsync_body':'null'}}),**plain},
    'rich-missing-words':{'track.richsync.get':call({'richsync':{'richsync_body':js([{'ts':1,'te':2}])}}),**plain},
    'rich-default-times':{'track.richsync.get':call({'richsync':{'richsync_body':js([{'l':[{'c':'North'}]}])}})},
    'rich-empty-words':{'track.richsync.get':call({'richsync':{'richsync_body':js([{'ts':1,'te':2,'l':[]}])}})},
    'rich-string-times':{'track.richsync.get':call({'richsync':{'richsync_body':js([{'ts':'1.2','te':'2.5','l':[{'c':'North','o':'0.1'}]}])}})},
    'rich-missing-char':{'track.richsync.get':call({'richsync':{'richsync_body':js([{'ts':1,'te':2,'l':[{'o':0}]}])}})},
    'subtitle-inline':{'track.subtitles.get':call({'subtitle_list':[{'subtitle':{'subtitle_body':'[00:01]North [00:02]Star'}}]})},
}.items(): add('musix-'+name,'Musixmatch',musix(calls))
(root/'manifest.json').write_text(json.dumps({'upstreamCommit':'3fc579b029c24a1f54ebb2fd002ee3624c85c7e7','cases':cases},indent=2)+'\n')
print('Seeded',len(cases),'synthetic cases')
