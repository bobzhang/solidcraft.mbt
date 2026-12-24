///|
/// A document with some of everything.
let sample : Bytes = b"<?xml version=\x221.0\x22 encoding=\x22UTF-8\x22?>\x0d\x0a<!-- before <the> & root -->\x0a<m:model xmlns:m=\x22urn:m\x22 xmlns=\x22urn:default\x22 unit=\x22milli&#x6d;eter\x22\x0a\x09m:note='say \x22hi\x22 &gt; 1' plain=\x22a\x09b\x0ac\x0d\x0ad&#9;&#10;e\x22>\x0a  <meta name=\x22caf\xc3\xa9 \xe6\x97\xa5\xe6\x9c\xac \xf0\x9f\x98\x80\x22>Tom &amp; Jerry &lt;3 &#169;\x0d\x0anext\x0dlast</meta>\x0a  <x:part xmlns:x=\x22urn:x\x22 x:face=\x221\x22 face=\x22 2 \x22/>\x0a  <inner xmlns=\x22\x22><leaf a=\x22&apos;&quot;\x22/><m:leaf m:a=\x221\x22/></inner>\x0a  <again xmlns=\x22urn:other\x22><again/></again >\x0a  <![CDATA[<not & a tag> ]] ]>]]><?target some data?>\x0a  <a.b-c_d x=\x22&lt;/>\x22 y=\x22>\x22></a.b-c_d>\x0a</m:model>\x0a"

///|
/// What `expat` (Python 3.9's `xml.parsers.expat`, with namespaces) reads in `sample`.
let sample_events : String =
  #|comment  before <the> & root 
  #|start {urn:m}model unit=[millimeter] {urn:m}note=[say "hi" > 1] plain=[a b c d\t\ne]
  #|text \n  
  #|start {urn:default}meta name=[café 日本 😀]
  #|text Tom & Jerry <3 ©\nnext\nlast
  #|end {urn:default}meta
  #|text \n  
  #|start {urn:x}part {urn:x}face=[1] face=[ 2 ]
  #|end {urn:x}part
  #|text \n  
  #|start inner
  #|start leaf a=['"]
  #|end leaf
  #|start {urn:m}leaf {urn:m}a=[1]
  #|end {urn:m}leaf
  #|end inner
  #|text \n  
  #|start {urn:other}again
  #|start {urn:other}again
  #|end {urn:other}again
  #|end {urn:other}again
  #|text \n  <not & a tag> ]] ]>
  #|instruction target some data
  #|text \n  
  #|start {urn:default}a.b-c_d x=[</>] y=[>]
  #|end {urn:default}a.b-c_d
  #|text \n
  #|end {urn:m}model
