#include "weather_mood_common.glsl"
    void main() {
      vec2 pixel=FlutterFragCoord().xy+tileOffset;
      vec2 uv=vec2(pixel.x/resolution.x,1.-pixel.y/resolution.y);
      float night=weather.y*(1.-twilight);
      float wet=weather.z;
      float fog=weather.w;
      vec2 screen=vec2((uv.x-.5)*resolution.x/resolution.y,uv.y);
      vec3 ray=normalize(vec3(screen.x*.9,.28+uv.y*.9,1.35));
      float aspect=resolution.x/resolution.y;
      vec2 lightCenter=weatherLightCenter(aspect);
      vec3 sunDir=normalize(vec3(lightCenter.x*.9,.28+lightCenter.y*.9,1.35));
      vec2 toSun=screen-lightCenter;
      float transmission=1.;
      float start=1.16/ray.y;
      float end=2.54/ray.y;
      float stride=(end-start)/float(CLOUD_STEPS);
      cloudFootprint=stride*2.1;
      float steps=cloudSteps();
      float lit=0.,height=0.;
      float fair=(1.-wet)*(1.-snowfall)*(1.-effects.w)*(1.-fog)*(1.-smoothstep(.20,.50,storm));
      float backlight=exp(-dot(toSun,toSun)/.34);
      float twilightLight=twilight*(.20+.45*backlight);
      // Stagger samples across the ray without a separate hash per step.
      float dither=fract(52.9829189*fract(dot(pixel,vec2(.06711056,.00583715))));
      if(weather.x>=.001) {
        for(int i=0;i<CLOUD_STEPS;i++) {
          if(float(i)>=steps) break;
          float offset=fract(dither+float(i)*.618034);
#ifndef CLOUD_LOW_NOISE
          // With closely spaced samples, less jitter keeps fine edges crisp.
          offset=.24+.52*offset;
#endif
          vec3 p=ray*(start+(float(i)+offset)*stride);
          float d=density(p);
          if(d>.005) {
            // Accumulate the visible height and sunlight with the same
            // weights as opacity. The colors only need mixing once per ray.
            float shade=density(p+sunDir*.16);
            float alpha=cloudOpacity(d,stride,steps-float(i));
            float weight=transmission*alpha;
            height+=weight*(p.y-1.16);
            lit+=weight*exp(-shade*1.55);
            transmission-=weight;
            if(transmission<.012) break;
          }
        }
      }
      // Cool skylight fills the shadows. The low sun warms the illuminated
      // faces much more than the undersides.
      float cover=1.-transmission;
      vec3 base=mix(vec3(.27,.33,.41),vec3(.465,.54,.635),fair);
      base=mix(base,vec3(.39,.38,.49),twilight*fair);
      // Keep the shaded side of thin daytime clouds cool across the whole sky.
      float cloudyDay=thinClouds*(1.-weather.y)*(1.-twilight);
      base=mix(base,vec3(.39,.447,.52),cloudyDay);
      vec3 ambient=base*cover+vec3(.23,.21,.18)*height;
      vec3 sunlight=mix(vec3(1.,.96,.88),vec3(1.,.57,.27),twilight);
      // The brightest edges are thin clouds close to the light source.
      float rim=transmission*backlight*fair;
      vec3 color=ambient+sunlight*lit*(.33+.045*fair+.125*backlight+.86*rim);
      color*=mix(vec3(1.),vec3(.66,.73,.80),wet)*(1.-storm*.36);
      color*=mix(vec3(1.),vec3(.17,.19,.23),night);
      // Fog, hail and driving rain share the same banks of mist.
      float mist=0.;
      if(fog+effects.y+effects.w>0.) {
        mist=fbm(vec3(screen.x*2.-time*.018,uv.y*3.,time*.009));
      }
      float veil=fog*(.68+.24*mist);
      vec3 fogColor=mix(vec3(.48,.57,.64),vec3(.80,.84,.86),uv.y*.55+mist*.45);
      fogColor=mix(fogColor,fogColor*vec3(.25,.255,.27),night);
      fogColor=mix(fogColor,fogColor*vec3(1.04,.91,.83),twilightLight);
      color=mix(color,fogColor,veil);
      // Lightning is painted over the cached clouds on every frame instead.
      vec3 hailTint=mix(vec3(.75,.77,.79),vec3(.177,.183,.195),night);
      hailTint=mix(hailTint,hailTint*vec3(1.02,.92,.84),twilightLight);
      color=mix(color,hailTint,effects.w*(.17+.12*mist));
      float rainVeil=effects.y*(.025+.045*mist);
      vec3 rainTint=mix(vec3(.41,.49,.57),vec3(.174,.181,.196),night);
      rainTint=mix(rainTint,vec3(.47,.45,.43),twilightLight);
      color=mix(color,rainTint,rainVeil);
      color=clamp(color,0.,1.);
      // Premultiplied atmosphere lets the native sky show through cloud gaps.
      float visibility=transmission*(1.-veil)*(1.-effects.w*(.17+.12*mist))*(1.-rainVeil);
      fragColor=vec4(min(color,vec3(1.-visibility)),1.-visibility);
    }
