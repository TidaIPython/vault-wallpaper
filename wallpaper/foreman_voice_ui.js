// Integration shim: use existing cap-protected readState/control callbacks and ONLY Claude's private Foreman handler.
// No network, microphone or model opened by this module. No fallback to owner-message's general route.
function makeForemanVoice({readState, control, sendForemanPrivate}) {
  if (![readState,control,sendForemanPrivate].every(x=>typeof x==='function')) throw Error('Private route unavailable');
  let inFlight=false, toggling=false, consumed='';
  const validId=x=>typeof x === 'string' && /^[a-f0-9]{32}$/.test(x);
  const micView=s=>{
    const listening=Boolean(s?.online&&s.target==="Foreman"&&s.phase==="Dictation"&&s.mic);
    const raw=typeof s?.level==="number"&&Number.isFinite(s.level)?s.level:0;
    const level=listening?Math.min(100,Math.max(0,raw)):0;
    return {listening,muted:!listening,level,brightness:listening?.35+.65*level/100:.25};
  };
  return {
    // Opening the text bubble is read-only and never requests mic access.
    open:async()=>micView(await readState()),
    view:micView,
    // Call only from an explicit click on the mic control; use real bridge state, not local optimistic state.
    async toggleMic(){
      if(toggling)return false; toggling=true;
      try{const s=await readState(); if(!s?.online||s.busy)return false;
        if(micView(s).listening){await control('foremanFinish');return true;}
        if(s.mic||s.target==="Foreman"&&s.phase==="Review"||["NativeCall","NativeStarting","Acknowledging","Speaking"].includes(s.phase))return false;
        await control('foremanStart');return true;
      }finally{toggling=false;}
    },
    start:()=>control('foremanStart'),
    finish:()=>control('foremanFinish'),
    cancel:()=>control('foremanCancel'),
    // Call only from deliberate click on Send privately to Foreman. Pass the ID of the visible review.
    async send(reviewId) {
      if(inFlight||!validId(reviewId)||reviewId===consumed)return false;
      inFlight=true;
      try {
        const s=await readState();
        if(!s?.online||s.target!=='Foreman'||s.phase!=='Review'||s.mic||s.busy||!s.foremanCanSend||s.foremanReviewId!==reviewId||!s.foremanReviewHeld&&s.transcriptMs<=0)return false;
        const text=typeof s.transcript==='string'?s.transcript.trim():'';
        if(!text||text.length>4096)return false;
        // Fail closed on ambiguous result. Do not blindly retry after a possibly completed send.
        consumed=reviewId;
        const result=await sendForemanPrivate({id:reviewId, text, private:true, about:''});
        if(result?.id!==reviewId)return false;
        if(result.accepted===true&&result.status==='accepted')return true;
        // Only definitive native rejections allow an explicit retry. Uncertain or malformed results stay consumed.
        if(result.accepted===false&&['draft_busy','busy','review_unavailable','invalid_length','unavailable'].includes(result.status))consumed='';
        return false;
      } finally {inFlight=false;}
    }
  };
}
if(typeof module!=='undefined'&&module.exports)module.exports=makeForemanVoice;
