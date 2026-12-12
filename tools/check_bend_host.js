// Java 8 Nashorn harness. Gervill itself interprets the exported SMF channel
// messages, including program select, RPN bend range, pitch wheel and note-off.
var AudioFormat=Java.type('javax.sound.sampled.AudioFormat');
var AudioInputStream=Java.type('javax.sound.sampled.AudioInputStream');
var AudioSystem=Java.type('javax.sound.sampled.AudioSystem');
var File=Java.type('java.io.File');
var MidiSystem=Java.type('javax.sound.midi.MidiSystem');
var Sequence=Java.type('javax.sound.midi.Sequence');
var ShortMessage=Java.type('javax.sound.midi.ShortMessage');
var MetaMessage=Java.type('javax.sound.midi.MetaMessage');
var SoftSynthesizer=Java.type('com.sun.media.sound.SoftSynthesizer');
var HashMap=Java.type('java.util.HashMap');
var JBoolean=Java.type('java.lang.Boolean');
var seq=MidiSystem.getSequence(new File(String(arguments[0])));
if(seq.getDivisionType()!==Sequence.PPQ)throw Error('fixture requires PPQ');
var bank=MidiSystem.getSoundbank(new File(String(arguments[1])));
var synth=new SoftSynthesizer(),wav=null,rx=null;
try {
  var fmt=new AudioFormat(44100,16,1,true,false),props=new HashMap();
  ['load default soundbank','reverb','chorus','auto gain control'].forEach(function(k){props.put(k,JBoolean.FALSE);});
  wav=synth.openStream(fmt,props);
  if(!synth.loadAllInstruments(bank))throw Error('Gervill did not load this bank');
  rx=synth.getReceiver();
  // Optional unbanked MTS dump. Only the first melodic channel opts in.
  if (arguments.length > 3) {
    var Files = Java.type('java.nio.file.Files');
    var SysexMessage = Java.type('javax.sound.midi.SysexMessage');
    var bytes = Files.readAllBytes(new File(String(arguments[3])).toPath());
    if (bytes.length !== 408 || (bytes[0] & 255) !== 240 || bytes[1] !== 126 ||
        bytes[2] !== 127 || bytes[3] !== 8 || bytes[4] !== 1 || bytes[5] !== 3 ||
        (bytes[407] & 255) !== 247) {
      throw Error('Expected universal 128-key MTS dump for tuning program 3');
    }
    var dump = new SysexMessage();
    dump.setMessage(bytes, bytes.length);
    rx.send(dump, -1);
    var melody = synth.getChannels()[0];
    melody.controlChange(101, 0);  // RPN 00 03 selects the tuning program.
    melody.controlChange(100, 3);
    melody.controlChange(6, 3);
    melody.controlChange(101, 127);
    melody.controlChange(100, 127);
  }
  var events=[],tracks=seq.getTracks();
  for(var t=0;t<tracks.length;t++){
    for(var j=0;j<tracks[t].size();j++){
      var e=tracks[t].get(j);
      events.push({tick:Number(e.getTick()),track:t,order:j,msg:e.getMessage()});
    }
  }
  events.sort(function(a,b){return a.tick-b.tick||a.track-b.track||a.order-b.order;});
  var tempo=500000,lastTick=0,microsec=0,ppq=Number(seq.getResolution());
  var seen={noteOn:0,programs:[],wheelValues:[],rpnDataEntry:0};
  for(var i=0;i<events.length;i++){
    var x=events[i],m=x.msg;
    microsec+=(x.tick-lastTick)*tempo/ppq;
    lastTick=x.tick;
    if(m instanceof MetaMessage){
      if(m.getType()===81){var v=m.getData();tempo=((v[0]&255)<<16)|((v[1]&255)<<8)|(v[2]&255);}
    } else if(m instanceof ShortMessage){
      switch(m.getCommand()){
        case 144:if(m.getData2()>0)seen.noteOn++;break;
        case 192:seen.programs.push(m.getData1());break;
        case 224:seen.wheelValues.push((m.getData2()<<7)+m.getData1());break;
        case 176:if(m.getData1()===6)seen.rpnDataEntry++;break;
      }
      rx.send(m,Math.round(microsec));
    } else {throw Error('fixture should have no non-SMF-channel data');}
  }
  var frames=Math.ceil((microsec+500000)/1000000*44100);
  var bounded=new AudioInputStream(wav,fmt,frames);
  var size=AudioSystem.write(bounded,Java.type('javax.sound.sampled.AudioFileFormat$Type').WAVE,new File(String(arguments[2])));
  print(JSON.stringify({java:String(java.lang.System.getProperty('java.runtime.version')),engine:String(synth.getDeviceInfo().getName()),bank:String(bank.getName()),instruments:bank.getInstruments().length,frames:frames,wavBytes:size,events:seen}));
} finally {if(rx!==null)rx.close();if(wav!==null)wav.close();synth.close();}
