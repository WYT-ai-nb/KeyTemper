// Original differential-test driver. The external Surge headers are test-only.
#include "Tunings.h"
#include <iomanip>
#include <iostream>
#include <fstream>
int main(int argc,char** argv) {
    if(argc != 2 && argc != 3) return 2;
    try {
        std::ifstream s(argv[1]); if(!s) return 2;
        auto scale=Tunings::readSCLStream(s);
        auto map=Tunings::tuneA69To(440.0);
        if(argc==3){std::ifstream k(argv[2]); if(!k) return 2; map=Tunings::readKBMStream(k);}
        Tunings::Tuning t(scale,map);
        std::cout << std::setprecision(17);
        for(int n=0;n<128;n++) {
            if(t.isMidiNoteMapped(n)) std::cout<<t.frequencyForMidiNote(n);
            else std::cout<<"x";
            std::cout<<'\n';
        }
    } catch(const std::exception& exc) { std::cerr<<exc.what()<<"\n"; return 2; }
}
