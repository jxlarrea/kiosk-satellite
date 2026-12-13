#version 460 core
// The Moon's near side as seen from Earth, brightness only. Declared first
// so it stays the first sampler whether or not the shared noise survives
// compilation.
uniform sampler2D moonMap;
#include "weather_mood_common.glsl"
    void main() {
      vec2 pixel=FlutterFragCoord().xy+tileOffset;
      vec2 uv=vec2(pixel.x/resolution.x,1.-pixel.y/resolution.y);
      float night=weather.y*(1.-twilight);
      float wet=weather.z;
      vec2 screen=vec2((uv.x-.5)*resolution.x/resolution.y,uv.y);
      vec2 toSun=screen-weatherLightCenter(resolution.x/resolution.y);
      float sunDistance=length(toSun);
      // Haze collects low in the sky. Near sunset the long path through
      // it gives a band of rose away from the sun and gold closer to it.
      float haze=exp(-uv.y*3.6);
      float glow=exp(-sunDistance*sunDistance/.30);
      vec3 zenith=mix(vec3(.045,.285,.57),vec3(.055,.205,.435),twilight);
      vec3 horizon=mix(vec3(.78,.87,.93),vec3(1.,.52,.36),twilight);
      vec3 sky=mix(zenith,horizon,haze);
      sky+=vec3(.09,.17,.21)*uv.y*(1.-uv.y);
      sky=mix(sky,vec3(.97,.57,.51),twilight*haze*(1.-haze)*1.55);
      sky=mix(sky,vec3(1.,.69,.34),twilight*glow*.74);
      vec3 overcast=mix(vec3(.15,.21,.30),vec3(.54,.60,.66),haze);
      sky=mix(sky,overcast,weather.x*.48+wet*.28);
      vec3 nightSky=mix(vec3(.012,.018,.042),vec3(.095,.115,.15),haze);
      sky=mix(sky,nightSky,night);
      sky*=1.-storm*.30;
      float sunVisibility=(1.-night)*(1.-wet)*(1.-snowfall)*(1.-storm);
      float warmth=.985+.015*sin(time*.21);
      // Forward scattering pales the sky around the sun.
      sky=mix(sky,mix(vec3(.92,.96,1.),vec3(1.,.87,.68),twilight),glow*.36*sunVisibility);
      sky+=mix(vec3(1.,.76,.43),vec3(1.,.68,.38),twilight)*exp(-sunDistance/.18)*.25*sunVisibility;
      // Glare keeps a long faint tail around the sun.
      float halo=exp(-sunDistance/.060)*.46*sunVisibility*warmth;
      sky=mix(sky,mix(vec3(1.,.96,.86),vec3(1.,.81,.54),twilight),halo);
      // Light clips to white at the disk and falls off steeply but without
      // a visible edge, like an overexposed photo.
      float bloom=exp(-max(sunDistance-.013,0.)/.017)*sunVisibility*warmth;
      sky+=mix(vec3(1.,.95,.84),vec3(1.,.84,.6),twilight)*bloom*1.1;
      float sun=(1.-smoothstep(.009,.021,sunDistance))*sunVisibility;
      vec2 moonP=toSun/.044;
      float moonDistance=length(moonP);
      float moonMask=1.-smoothstep(.97,1.02,moonDistance);
      vec3 moonColor=vec3(0.);
      if(night>.001 && moonMask>.001) {
      float albedo=texture(moonMap,clamp(moonP*vec2(.5,-.5)+.5,0.,1.)).r;
      vec3 normal=vec3(moonP,sqrt(max(0.,1.-dot(moonP,moonP))));
      float moonLight=clamp(dot(normal,normalize(vec3(-.55,.15,1.))),0.,1.);
      moonColor=vec3(.98,.99,1.)*(.45+albedo*.6)*(.78+moonLight*.22);
      }
      // Sized with the disk, and kept faint so the photo stays crisp.
      float moonBloom=exp(-sunDistance*sunDistance/.017)*.16
        +exp(-sunDistance*sunDistance/.104)*.04;
      sky+=vec3(.96,.97,1.)*moonBloom*night;
      // The disk is never dimmer than the bloom it sits in, which already clips
      // to white near a low sun.
      vec3 celestial=mix(sky,max(sky,mix(vec3(1.,1.,.98),vec3(1.,.93,.76),twilight)),sun);
      celestial=mix(celestial,moonColor,moonMask*night);
      fragColor=vec4(clamp(celestial,0.,1.),1.);
    }
